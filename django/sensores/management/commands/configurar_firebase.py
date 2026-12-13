"""
Configura la seguridad de Firebase con la cuenta de servicio de Django (serviceAccountKey.json).

    python manage.py configurar_firebase                     # todo: proveedor, nodo y reglas
    python manage.py configurar_firebase --node-id WEMOS-D1-02
    python manage.py configurar_firebase --rotar-clave       # nueva contraseña para el nodo
    python manage.py configurar_firebase --solo-reglas

Qué hace:
  1. Habilita el acceso con correo y contraseña en Firebase Authentication (lo usan los nodos).
  2. Crea (o rota) un usuario de Firebase propio para el nodo e imprime su contraseña
     para ponerla en nodo/CuidadodeTerneros/secrets.h.
  3. Registra el nodo en /nodos_autorizados/<uid> (solo esos usuarios pueden escribir telemetría).
  4. Despliega database.rules.json (raíz del repositorio) en Realtime Database.
"""
import json
import secrets
from pathlib import Path

from django.conf import settings
from django.core.management.base import BaseCommand, CommandError
from django.utils import timezone
from firebase_admin import auth as fb_auth
from firebase_admin import db as fb_db
from google.auth.transport.requests import AuthorizedSession
from google.oauth2 import service_account

SCOPES = [
    "https://www.googleapis.com/auth/cloud-platform",
    "https://www.googleapis.com/auth/firebase.database",
    "https://www.googleapis.com/auth/userinfo.email",
]


class Command(BaseCommand):
    help = "Configura la seguridad de Firebase: usuario del nodo, nodos autorizados y reglas."

    def add_arguments(self, parser):
        parser.add_argument("--node-id", default="WEMOS-D1-01")
        parser.add_argument("--rotar-clave", action="store_true")
        parser.add_argument("--solo-reglas", action="store_true")
        parser.add_argument("--corral", type=int, default=None,
                            help="Corral que simula el nodo (solo con --guardar-en).")
        parser.add_argument("--perfil", default="completo",
                            help="Sensores del nodo simulado: completo o arduino (solo con --guardar-en).")
        parser.add_argument("--guardar-en", default=None,
                            help="Guarda las credenciales del nodo en este JSON (simulador) en vez de mostrarlas. "
                                 "Siempre genera una contraseña nueva.")
        parser.add_argument("--reglas", default=str(Path(settings.BASE_DIR).parent / "database.rules.json"))

    def handle(self, *args, **opts):
        ruta_cred = Path(settings.FIREBASE_CREDENTIALS)
        if not ruta_cred.exists():
            raise CommandError(f"No existe la cuenta de servicio: {ruta_cred}")
        cred = service_account.Credentials.from_service_account_file(str(ruta_cred), scopes=SCOPES)
        sesion = AuthorizedSession(cred)
        proyecto = settings.FIREBASE_PROJECT_ID

        if not opts["solo_reglas"]:
            self._habilitar_correo(sesion, proyecto)
            if opts["guardar_en"]:
                # El simulador necesita la contraseña: se rota siempre y se escribe en el archivo.
                email, clave = self._configurar_nodo(opts["node_id"], True, mostrar=False)
                self._guardar_credenciales(Path(opts["guardar_en"]), opts, email, clave)
            else:
                self._configurar_nodo(opts["node_id"], opts["rotar_clave"])
        self._desplegar_reglas(sesion, Path(opts["reglas"]))

    def _habilitar_correo(self, sesion, proyecto):
        url = (f"https://identitytoolkit.googleapis.com/admin/v2/projects/{proyecto}/config"
               "?updateMask=signIn.email.enabled,signIn.email.passwordRequired")
        resp = sesion.patch(url, json={"signIn": {"email": {"enabled": True, "passwordRequired": True}}})
        if resp.status_code >= 400:
            raise CommandError(f"No se pudo habilitar correo/contraseña ({resp.status_code}): {resp.text[:300]}")
        self.stdout.write(self.style.SUCCESS("Firebase Auth: acceso con correo y contraseña habilitado."))

    def _guardar_credenciales(self, ruta, opts, email, clave):
        datos = {}
        if ruta.exists():
            datos = json.loads(ruta.read_text(encoding="utf-8"))
        datos["database_url"] = settings.FIREBASE_DATABASE_URL.rstrip("/")
        nodos = [n for n in datos.get("nodos", []) if n.get("node_id") != opts["node_id"]]
        nodos.append({
            "node_id": opts["node_id"],
            "corral_id": opts["corral"] or 1,
            "perfil": opts["perfil"],
            "email": email,
            "password": clave,
        })
        datos["nodos"] = sorted(nodos, key=lambda n: (n["corral_id"], n["node_id"]))
        ruta.parent.mkdir(parents=True, exist_ok=True)
        ruta.write_text(json.dumps(datos, indent=2, ensure_ascii=False), encoding="utf-8")
        self.stdout.write(self.style.SUCCESS(f"Credenciales del nodo simulado guardadas en {ruta} (no se versiona)."))

    def _configurar_nodo(self, node_id, rotar, mostrar=True):
        email = f"{node_id.lower()}@nodos.moncodairy.cl"
        clave = None
        try:
            usuario = fb_auth.get_user_by_email(email)
            if rotar:
                clave = secrets.token_urlsafe(24)
                fb_auth.update_user(usuario.uid, password=clave)
        except fb_auth.UserNotFoundError:
            clave = secrets.token_urlsafe(24)
            usuario = fb_auth.create_user(email=email, password=clave, display_name=f"Nodo {node_id}")

        fb_db.reference(f"nodos_autorizados/{usuario.uid}").set({
            "node_id": node_id,
            "email": email,
            "autorizado_en": timezone.now().isoformat(),
        })
        self.stdout.write(self.style.SUCCESS(f"Nodo {node_id} autorizado (uid {usuario.uid})."))
        if not mostrar:
            return email, clave
        if clave:
            self.stdout.write("Copia en nodo/CuidadodeTerneros/secrets.h (no se mostrará de nuevo):")
            self.stdout.write(f'  #define NODE_EMAIL    "{email}"')
            self.stdout.write(f'  #define NODE_PASSWORD "{clave}"')
        else:
            self.stdout.write("El usuario ya existía; su contraseña no cambió (usa --rotar-clave para generar otra).")

    def _desplegar_reglas(self, sesion, ruta):
        if not ruta.exists():
            raise CommandError(f"No existe el archivo de reglas: {ruta}")
        reglas = ruta.read_text(encoding="utf-8")
        json.loads(reglas)  # valida que sea JSON
        url = f"{settings.FIREBASE_DATABASE_URL.rstrip('/')}/.settings/rules.json"
        resp = sesion.put(url, data=reglas.encode("utf-8"))
        if resp.status_code >= 400:
            raise CommandError(f"Firebase rechazó las reglas ({resp.status_code}): {resp.text[:500]}")
        self.stdout.write(self.style.SUCCESS(f"Reglas desplegadas en {settings.FIREBASE_DATABASE_URL}."))
