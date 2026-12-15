from unittest.mock import patch
from django.core.cache import cache
from django.test import TestCase, override_settings
from django.utils import timezone
from rest_framework import status
from rest_framework.test import APIClient

from .authentication import construir_permisos_rol
from .firebase_service import (
    clasificar_nivel_humedad,
    evaluar_riesgos_sanitarios,
    validar_registro_telemetria,
)
from .models import (
    Alerta,
    Animal,
    CollarRfid,
    EventoSanitario,
    LecturaSensor,
    Rol,
    Sensor,
    Tratamiento,
    Usuario,
)


MOCK_TELEMETRIA_RECORDS = [
    {
        "id": "-P6_6OSISXnP9rE2JuBi",
        "dispositivo": "ESP8266_Sensor1",
        "corral_id": 1,
        "temperatura_celsius": 8.5,
        "humedad_ambiente_pct": 82.0,
        "timestamp": "2026-11-16T16:08:02Z",
        "fecha_local": "2026-11-16 13:08:02",
        "nivel_humedad": "CRITICO",
        "temperatura_baja": True,
        "rango_fisico_valido": True,
        "alertas_detectadas": [
            {
                "tipo_alerta": "ESTRES_FRIO_TERNERO",
                "nivel": "ROJO",
                "valor": 8.5,
                "unidad": "°C",
                "fecha_hora": "2026-11-16T16:08:02Z",
                "estado_lectura": "PENDIENTE",
                "mensaje": "¡ALERTA DE FRÍO EN TERNERERA!",
            },
            {
                "tipo_alerta": "CAMAS_CALIENTES_HUMEDAD",
                "nivel": "ROJO",
                "valor": 82.0,
                "unidad": "%",
                "fecha_hora": "2026-11-16T16:08:02Z",
                "estado_lectura": "PENDIENTE",
                "mensaje": "¡ALERTA DE CAMA HÚMEDA!",
            },
        ],
    }
]


class MoncoDairyAPISecurityAndFirebaseTests(TestCase):
    def setUp(self):
        cache.clear()
        self.client = APIClient()
        self.rol_admin = Rol.objects.create(nombre="ADMINISTRADOR", descripcion="Control total del sistema")
        self.rol_veterinario = Rol.objects.create(nombre="VETERINARIO", descripcion="Salud animal")
        self.rol_ternerero = Rol.objects.create(nombre="TERNERERO", descripcion="Operador de ternerera")

        # Crear usuario administrador vía endpoint de registro inicial (bootstrapping)
        resp_reg = self.client.post(
            "/api/auth/registro-pin/",
            {
                "nombre": "Admin MoncoDairy",
                "email": "admin@moncodairy.cl",
                "rol": self.rol_admin.id,
                "pin": "123456",
                "activo": True,
            },
            format="json",
        )
        self.assertEqual(resp_reg.status_code, status.HTTP_201_CREATED)

        # Iniciar sesión para obtener JWT
        resp_login = self.client.post(
            "/api/auth/login-pin/",
            {"email": "admin@moncodairy.cl", "pin": "123456"},
            format="json",
        )
        self.assertEqual(resp_login.status_code, status.HTTP_200_OK)
        self.access_token = resp_login.data["tokens"]["access"]
        self.refresh_token = resp_login.data["tokens"]["refresh"]
        self.auth_client = APIClient()
        self.auth_client.credentials(HTTP_AUTHORIZATION=f"Bearer {self.access_token}")

    def test_acceso_no_autenticado_bloqueado(self):
        """Verifica que los endpoints protegidos rechacen peticiones sin token JWT."""
        for endpoint in ["/api/telemetria/", "/api/corrales/", "/api/sensores/", "/api/alertas/"]:
            resp = self.client.get(endpoint)
            self.assertIn(resp.status_code, [status.HTTP_401_UNAUTHORIZED, status.HTTP_403_FORBIDDEN])

    def test_login_pin_invalido_e_inactivo_rechazado(self):
        """Verifica validación de PIN de 6 dígitos, credenciales incorrectas y usuario inactivo."""
        resp_wrong = self.client.post(
            "/api/auth/login-pin/",
            {"email": "admin@moncodairy.cl", "pin": "999999"},
            format="json",
        )
        self.assertEqual(resp_wrong.status_code, status.HTTP_401_UNAUTHORIZED)

        resp_formato = self.client.post(
            "/api/auth/login-pin/",
            {"email": "admin@moncodairy.cl", "pin": "12ab56"},
            format="json",
        )
        self.assertEqual(resp_formato.status_code, status.HTTP_400_BAD_REQUEST)

        # Usuario inactivo no puede iniciar sesión
        self.auth_client.post(
            "/api/auth/registro-pin/",
            {
                "nombre": "Inactivo",
                "email": "inactivo@moncodairy.cl",
                "rol": self.rol_ternerero.id,
                "pin": "654321",
                "activo": False,
            },
            format="json",
        )
        resp_inactivo = self.client.post(
            "/api/auth/login-pin/",
            {"email": "inactivo@moncodairy.cl", "pin": "654321"},
            format="json",
        )
        self.assertEqual(resp_inactivo.status_code, status.HTTP_401_UNAUTHORIZED)

    def test_rate_limiting_login_pin(self):
        """Verifica que tras exceder el límite de intentos de login por minuto se bloquee con HTTP 429."""
        codigos = []
        for _ in range(6):
            r = self.client.post(
                "/api/auth/login-pin/",
                {"email": "admin@moncodairy.cl", "pin": "000000"},
                format="json",
            )
            codigos.append(r.status_code)
        self.assertIn(status.HTTP_429_TOO_MANY_REQUESTS, codigos)

    def test_refresh_token_jwt_preserva_rbac(self):
        """Verifica que /api/auth/token/refresh/ emita un nuevo access token válido para Usuario."""
        resp_refresh = self.client.post(
            "/api/auth/token/refresh/",
            {"refresh": self.refresh_token},
            format="json",
        )
        self.assertEqual(resp_refresh.status_code, status.HTTP_200_OK)
        self.assertIn("access", resp_refresh.data)
        self.assertIn("refresh", resp_refresh.data)

        # Usar el nuevo access token para consultar un endpoint protegido
        nuevo_cliente = APIClient()
        nuevo_cliente.credentials(HTTP_AUTHORIZATION=f"Bearer {resp_refresh.data['access']}")
        resp_sensores = nuevo_cliente.get("/api/sensores/")
        self.assertEqual(resp_sensores.status_code, status.HTTP_200_OK)

        # Token refresh inválido debe retornar 401
        resp_invalido = self.client.post(
            "/api/auth/token/refresh/",
            {"refresh": "token.invalido.corrupto"},
            format="json",
        )
        self.assertEqual(resp_invalido.status_code, status.HTTP_401_UNAUTHORIZED)

    def test_rbac_roles_y_permisos_sensores_y_usuarios(self):
        """Verifica que solo ADMINISTRADOR gestione roles/usuarios y que TERNERERO no pueda crear sensores."""
        # Admin crea un usuario TERNERERO
        resp_tern = self.auth_client.post(
            "/api/auth/registro-pin/",
            {
                "nombre": "Operador Ternerera",
                "email": "ternerero@moncodairy.cl",
                "rol": self.rol_ternerero.id,
                "pin": "112233",
                "activo": True,
            },
            format="json",
        )
        self.assertEqual(resp_tern.status_code, status.HTTP_201_CREATED)

        login_tern = self.client.post(
            "/api/auth/login-pin/",
            {"email": "ternerero@moncodairy.cl", "pin": "112233"},
            format="json",
        )
        tern_client = APIClient()
        tern_client.credentials(HTTP_AUTHORIZATION=f"Bearer {login_tern.data['tokens']['access']}")

        # Ternerero NO puede registrar otros usuarios ni crear roles (403)
        resp_reg_prohibido = tern_client.post(
            "/api/auth/registro-pin/",
            {
                "nombre": "Otro",
                "email": "otro@moncodairy.cl",
                "rol": self.rol_ternerero.id,
                "pin": "445566",
            },
            format="json",
        )
        self.assertEqual(resp_reg_prohibido.status_code, status.HTTP_403_FORBIDDEN)

        # Ternerero puede listar sensores pero NO crear sensores (403)
        self.assertEqual(tern_client.get("/api/sensores/").status_code, status.HTTP_200_OK)
        resp_sensor_prohibido = tern_client.post(
            "/api/sensores/",
            {"ubicacion": "Ternerera 2", "tipo": "HUMEDAD", "estado": "ACTIVO"},
            format="json",
        )
        self.assertEqual(resp_sensor_prohibido.status_code, status.HTTP_403_FORBIDDEN)

        # Admin SÍ puede crear sensores y roles
        resp_sensor_ok = self.auth_client.post(
            "/api/sensores/",
            {"ubicacion": "Ternerera 2", "tipo": "HUMEDAD", "estado": "ACTIVO"},
            format="json",
        )
        self.assertEqual(resp_sensor_ok.status_code, status.HTTP_201_CREATED)

        resp_rol_ok = self.auth_client.post(
            "/api/auth/roles/",
            {"nombre": "PARTERO", "descripcion": "Encargado de maternidad"},
            format="json",
        )
        self.assertEqual(resp_rol_ok.status_code, status.HTTP_201_CREATED)
        self.assertEqual(self.auth_client.get("/api/auth/roles/").status_code, status.HTTP_200_OK)

        # Matriz RBAC por rol
        perm_lechero = construir_permisos_rol("LECHERO")
        self.assertTrue(perm_lechero["acceso_ordenia"])
        self.assertFalse(perm_lechero["acceso_maternidad"])
        self.assertFalse(perm_lechero["acceso_admin"])

    @patch("sensores.firebase_service.FirebaseService.obtener_telemetria", return_value=MOCK_TELEMETRIA_RECORDS)
    def test_obtener_telemetria_ultima_corrales_e_historial_firebase(self, _mock_fb):
        """Verifica telemetría, última lectura, estado de los 20 corrales e historial por corral."""
        resp_tel = self.auth_client.get("/api/telemetria/?limit=10")
        self.assertEqual(resp_tel.status_code, status.HTTP_200_OK)
        self.assertEqual(resp_tel.data["total"], 1)
        self.assertEqual(resp_tel.data["datos"][0]["dispositivo"], "ESP8266_Sensor1")

        resp_ultima = self.auth_client.get("/api/telemetria/ultima/")
        self.assertEqual(resp_ultima.status_code, status.HTTP_200_OK)
        self.assertEqual(resp_ultima.data["lectura"]["temperatura_celsius"], 8.5)

        resp_corrales = self.auth_client.get("/api/corrales/")
        self.assertEqual(resp_corrales.status_code, status.HTTP_200_OK)
        self.assertEqual(resp_corrales.data["total"], 20)
        corral_1 = resp_corrales.data["corrales"][0]
        self.assertTrue(corral_1["enVivo"])
        self.assertEqual(corral_1["humedad"], 82.0)
        self.assertEqual(corral_1["temperatura"], 8.5)

        resp_hist = self.auth_client.get("/api/corrales/1/historial/?limit=10")
        self.assertEqual(resp_hist.status_code, status.HTTP_200_OK)
        self.assertEqual(resp_hist.data["corral_id"], 1)
        self.assertEqual(resp_hist.data["total_registros"], 1)

        # Corral fuera de rango (1..100)
        resp_hist_invalido = self.auth_client.get("/api/corrales/150/historial/")
        self.assertEqual(resp_hist_invalido.status_code, status.HTTP_400_BAD_REQUEST)

    @patch("sensores.firebase_service.FirebaseService.publicar_alerta", return_value="-MockAlertKey")
    @patch("sensores.firebase_service.FirebaseService.publicar_telemetria")
    def test_publicar_telemetria_directa_firebase(self, mock_pub_tel, _mock_pub_alerta):
        """Verifica POST /api/telemetria/ hacia Firebase validando rangos y alertas."""
        mock_pub_tel.return_value = {
            **MOCK_TELEMETRIA_RECORDS[0],
            "id": "-MockNewTelKey",
        }
        resp_ok = self.auth_client.post(
            "/api/telemetria/",
            {
                "dispositivo": "ESP8266_Sensor1",
                "corral_id": 1,
                "temperatura_celsius": 8.5,
                "humedad_ambiente_pct": 82.0,
            },
            format="json",
        )
        self.assertEqual(resp_ok.status_code, status.HTTP_201_CREATED)
        self.assertEqual(resp_ok.data["registro"]["id"], "-MockNewTelKey")

        # Temperatura fuera de rango permitido en el serializer (> 45°C)
        resp_bad = self.auth_client.post(
            "/api/telemetria/",
            {
                "dispositivo": "ESP8266_Sensor1",
                "corral_id": 1,
                "temperatura_celsius": 60.0,
                "humedad_ambiente_pct": 50.0,
            },
            format="json",
        )
        self.assertEqual(resp_bad.status_code, status.HTTP_400_BAD_REQUEST)

    @patch("sensores.firebase_service.FirebaseService.obtener_telemetria", return_value=MOCK_TELEMETRIA_RECORDS)
    def test_sincronizar_firebase_con_bd_idempotencia_y_gestion_alertas(self, _mock_fb):
        """Verifica sincronización idempotente Firebase -> BD y ciclo de vida de alertas (PENDIENTE -> LEIDA -> RESUELTA)."""
        resp_sync = self.auth_client.post("/api/firebase/sincronizar/", {"limit": 10}, format="json")
        self.assertEqual(resp_sync.status_code, status.HTTP_200_OK)
        self.assertEqual(resp_sync.data["resumen"]["lecturas_locales_creadas"], 2)
        self.assertEqual(resp_sync.data["resumen"]["alertas_generadas"], 2)
        self.assertEqual(Alerta.objects.count(), 2)

        # Segunda sincronización con los mismos timestamps no debe duplicar lecturas ni alertas
        resp_sync_2 = self.auth_client.post("/api/firebase/sincronizar/", {"limit": 10}, format="json")
        self.assertEqual(resp_sync_2.status_code, status.HTTP_200_OK)
        self.assertEqual(resp_sync_2.data["resumen"]["lecturas_locales_creadas"], 0)
        self.assertEqual(Alerta.objects.count(), 2)

        # Consultar listado de alertas filtrando por PENDIENTE
        resp_list = self.auth_client.get("/api/alertas/?estado_lectura=PENDIENTE")
        self.assertEqual(resp_list.status_code, status.HTTP_200_OK)
        self.assertEqual(resp_list.data["total_bd"], 2)

        # Actualizar estado de alerta a LEIDA y luego a RESUELTA
        alerta_id = resp_list.data["alertas"][0]["id"]
        resp_patch = self.auth_client.patch(
            f"/api/alertas/{alerta_id}/",
            {"estado_lectura": "LEIDA"},
            format="json",
        )
        self.assertEqual(resp_patch.status_code, status.HTTP_200_OK)
        self.assertEqual(resp_patch.data["alerta"]["estado_lectura"], "LEIDA")

        # Estado inválido debe retornar 400
        resp_patch_bad = self.auth_client.patch(
            f"/api/alertas/{alerta_id}/",
            {"estado_lectura": "DESCONOCIDO"},
            format="json",
        )
        self.assertEqual(resp_patch_bad.status_code, status.HTTP_400_BAD_REQUEST)

    @patch("sensores.firebase_service.FirebaseService.publicar_telemetria", return_value={"id": "-MockPushId"})
    @patch("sensores.firebase_service.FirebaseService.publicar_alerta", return_value="-MockAlertId")
    @patch("sensores.firebase_service.FirebaseService.obtener_ultima_lectura", return_value=MOCK_TELEMETRIA_RECORDS[0])
    def test_ingesta_iot_y_filtro_rango_fisico(self, _m1, _m2, _m3):
        """Verifica ingesta IoT válida (frío, calor, humedad), validación de corral y descarte fuera de rango."""
        sensor_temp = Sensor.objects.create(ubicacion="Ternerera Corral 1", tipo="TEMPERATURA", estado="ACTIVO")
        sensor_hum = Sensor.objects.create(ubicacion="Ternerera Corral 1", tipo="HUMEDAD", estado="ACTIVO")

        # Lectura fuera de rango físico (> 45°C)
        resp_invalida = self.auth_client.post(
            "/api/iot/ingesta/",
            {"sensor_id": sensor_temp.id, "valor": 95.0, "unidad": "°C"},
            format="json",
        )
        self.assertEqual(resp_invalida.status_code, status.HTTP_400_BAD_REQUEST)

        # Corral inválido
        resp_corral_invalido = self.auth_client.post(
            "/api/iot/ingesta/",
            {"sensor_id": sensor_temp.id, "valor": 15.0, "unidad": "°C", "corral_id": "invalido"},
            format="json",
        )
        self.assertEqual(resp_corral_invalido.status_code, status.HTTP_400_BAD_REQUEST)

        # Lectura crítica por frío (< 10°C)
        resp_frio = self.auth_client.post(
            "/api/iot/ingesta/",
            {"sensor_id": sensor_temp.id, "valor": 7.5, "unidad": "°C", "dispositivo": "ESP8266_Sensor1"},
            format="json",
        )
        self.assertEqual(resp_frio.status_code, status.HTTP_201_CREATED)
        self.assertEqual(resp_frio.data["alertas_generadas"][0]["tipo_alerta"], "ESTRES_FRIO_TERNERO")

        # Lectura de alerta por calor (> 25°C)
        resp_calor = self.auth_client.post(
            "/api/iot/ingesta/",
            {"sensor_id": sensor_temp.id, "valor": 28.0, "unidad": "°C", "dispositivo": "ESP8266_Sensor1"},
            format="json",
        )
        self.assertEqual(resp_calor.status_code, status.HTTP_201_CREATED)
        self.assertEqual(resp_calor.data["alertas_generadas"][0]["tipo_alerta"], "ESTRES_CALOR_TERNERO")

        # Lectura crítica por humedad de cama (>= 80%)
        resp_hum = self.auth_client.post(
            "/api/iot/ingesta/",
            {"sensor_id": sensor_hum.id, "valor": 85.0, "unidad": "%", "dispositivo": "ESP8266_Sensor1"},
            format="json",
        )
        self.assertEqual(resp_hum.status_code, status.HTTP_201_CREATED)
        self.assertEqual(resp_hum.data["alertas_generadas"][0]["tipo_alerta"], "CAMAS_CALIENTES_HUMEDAD")

    def test_verificacion_rfid_bloqueo_y_habilitacion_ordena(self):
        """Verifica bloqueo de ordeña por antibiótico, animal sano y validaciones de bajada/collar."""
        collar_bloq = CollarRfid.objects.create(codigo="RFID-VACA-001", activo=True)
        evento = EventoSanitario.objects.create(
            fecha_hora=timezone.now(),
            descripcion="Mastitis clínica",
            gravedad="ALTA",
        )
        Animal.objects.create(
            evento_sanitario=evento,
            collar_rfid=collar_bloq,
            fecha_nacimiento=timezone.now().date(),
            estado="EN_TRATAMIENTO",
        )
        Tratamiento.objects.create(
            evento_sanitario=evento,
            medicamento="Cefalosporina",
            dosis="10ml",
            fecha_inicio=timezone.now().date(),
            fecha_fin=None,
            bloqueo_leche=True,
        )

        resp_bloq = self.auth_client.post(
            "/api/ordeña/rfid/",
            {"codigo_rfid": "RFID-VACA-001", "bajada": 12},
            format="json",
        )
        self.assertEqual(resp_bloq.status_code, status.HTTP_200_OK)
        self.assertTrue(resp_bloq.data["bloquear_ordenia"])
        self.assertEqual(resp_bloq.data["color"], "ROJO")

        # Animal sano en ruta ASCII /api/ordena/rfid/
        collar_sano = CollarRfid.objects.create(codigo="RFID-VACA-002", activo=True)
        Animal.objects.create(
            evento_sanitario=None,
            collar_rfid=collar_sano,
            fecha_nacimiento=timezone.now().date(),
            estado="SANO",
        )
        resp_sano = self.auth_client.post(
            "/api/ordena/rfid/",
            {"codigo_rfid": "RFID-VACA-002", "bajada": 5},
            format="json",
        )
        self.assertEqual(resp_sano.status_code, status.HTTP_200_OK)
        self.assertFalse(resp_sano.data["bloquear_ordenia"])
        self.assertEqual(resp_sano.data["color"], "VERDE")

        # Bajada fuera de rango (1..38)
        resp_bajada_invalida = self.auth_client.post(
            "/api/ordena/rfid/",
            {"codigo_rfid": "RFID-VACA-002", "bajada": 39},
            format="json",
        )
        self.assertEqual(resp_bajada_invalida.status_code, status.HTTP_400_BAD_REQUEST)

        # Collar no registrado
        resp_no_existe = self.auth_client.post(
            "/api/ordena/rfid/",
            {"codigo_rfid": "RFID-INEXISTENTE", "bajada": 1},
            format="json",
        )
        self.assertEqual(resp_no_existe.status_code, status.HTTP_404_NOT_FOUND)

    def test_funciones_dominio_y_esquema_openapi(self):
        """Verifica validadores puros de telemetría/humedad y generación del esquema OpenAPI."""
        self.assertEqual(clasificar_nivel_humedad(80.0), "CRITICO")
        self.assertEqual(clasificar_nivel_humedad(65.0), "ALERTA")
        self.assertEqual(clasificar_nivel_humedad(50.0), "OK")

        # Registro corrupto o con tipos booleanos debe ser descartado
        self.assertIsNone(validar_registro_telemetria("id1", "no-es-dict"))
        self.assertIsNone(
            validar_registro_telemetria(
                "id2",
                {
                    "dispositivo": "ESP8266",
                    "lecturas_crudas": {"temperatura_celsius": True, "humedad_ambiente_pct": 50},
                },
            )
        )

        # Esquema OpenAPI y Swagger UI responden 200 OK
        resp_schema = self.auth_client.get("/api/schema/")
        self.assertEqual(resp_schema.status_code, status.HTTP_200_OK)
        resp_docs = self.auth_client.get("/api/docs/")
        self.assertEqual(resp_docs.status_code, status.HTTP_200_OK)




class FirebaseLoginTests(TestCase):
    """Ingreso con Google vía Firebase Auth: solo correos autorizados y activos en Django."""

    URL = "/api/auth/firebase/"
    VERIFY = "sensores.views.google_id_token.verify_firebase_token"
    INFO_OK = {"email": "Ana@Example.com", "email_verified": True, "firebase": {"sign_in_provider": "google.com"}}

    def setUp(self):
        cache.clear()
        self.client = APIClient()
        self.rol = Rol.objects.create(nombre="VETERINARIO")

    def _post(self):
        return self.client.post(self.URL, {"id_token": "token-falso"}, format="json")

    def test_token_invalido_responde_401(self):
        with patch(self.VERIFY, side_effect=ValueError("malo")):
            self.assertEqual(self._post().status_code, status.HTTP_401_UNAUTHORIZED)

    def test_proveedor_distinto_de_google_responde_401(self):
        info = {**self.INFO_OK, "firebase": {"sign_in_provider": "password"}}
        with patch(self.VERIFY, return_value=info):
            self.assertEqual(self._post().status_code, status.HTTP_401_UNAUTHORIZED)

    def test_correo_no_autorizado_responde_403(self):
        with patch(self.VERIFY, return_value=self.INFO_OK):
            self.assertEqual(self._post().status_code, status.HTTP_403_FORBIDDEN)

    def test_correo_desactivado_responde_403(self):
        Usuario.objects.create(rol=self.rol, nombre="Ana", email="ana@example.com", password_hash="x", activo=False)
        with patch(self.VERIFY, return_value=self.INFO_OK):
            self.assertEqual(self._post().status_code, status.HTTP_403_FORBIDDEN)

    def test_autorizado_recibe_tokens_y_permisos(self):
        Usuario.objects.create(rol=self.rol, nombre="Ana", email="ana@example.com", password_hash="x", activo=True)
        with patch(self.VERIFY, return_value=self.INFO_OK):
            resp = self._post()
        self.assertEqual(resp.status_code, status.HTTP_200_OK)
        self.assertIn("access", resp.data["tokens"])
        self.assertEqual(resp.data["permisos"]["rol"], "VETERINARIO")
        self.assertTrue(resp.data["permisos"]["editar_umbrales"])
        self.assertFalse(resp.data["permisos"]["gestionar_usuarios"])


class RbacUsuariosYSyncTests(TestCase):
    """Permisos por rol: gestión de usuarios y sincronización."""

    def setUp(self):
        cache.clear()
        self.roles = {n: Rol.objects.create(nombre=n) for n in ["ADMINISTRADOR", "TERNERERO", "LECHERO"]}
        self.admin = Usuario.objects.create(rol=self.roles["ADMINISTRADOR"], nombre="Admin",
                                            email="admin@example.com", password_hash="x")
        self.lechero = Usuario.objects.create(rol=self.roles["LECHERO"], nombre="Luis",
                                              email="luis@example.com", password_hash="x")
        self.ternerero = Usuario.objects.create(rol=self.roles["TERNERERO"], nombre="Tere",
                                                email="tere@example.com", password_hash="x")

    def _cliente(self, usuario):
        c = APIClient()
        c.credentials(HTTP_AUTHORIZATION="Bearer " + generar_tokens_para_usuario(usuario)["access"])
        return c

    def test_mapa_de_permisos(self):
        lechero = construir_permisos_rol("LECHERO")
        self.assertFalse(lechero["ver_indices"])
        self.assertFalse(lechero["recibir_alertas"])
        partero = construir_permisos_rol("PARTERO")
        self.assertTrue(partero["ver_maternidad"])
        self.assertFalse(partero["editar_umbrales"])
        self.assertTrue(construir_permisos_rol("ADMINISTRADOR")["gestionar_usuarios"])

    def test_solo_admin_gestiona_usuarios(self):
        self.assertEqual(self._cliente(self.ternerero).get("/api/usuarios/").status_code, status.HTTP_403_FORBIDDEN)
        admin = self._cliente(self.admin)
        self.assertEqual(admin.get("/api/usuarios/").status_code, status.HTTP_200_OK)
        resp = admin.post("/api/usuarios/", {"email": "Nuevo@Example.com", "nombre": "Nuevo", "rol": "partero"},
                          format="json")
        self.assertEqual(resp.status_code, status.HTTP_201_CREATED)
        nuevo = Usuario.objects.get(email="nuevo@example.com")
        self.assertEqual(nuevo.rol.nombre, "PARTERO")
        resp = admin.patch(f"/api/usuarios/{nuevo.id}/", {"activo": False}, format="json")
        self.assertEqual(resp.status_code, status.HTTP_200_OK)
        self.assertFalse(Usuario.objects.get(id=nuevo.id).activo)

    def test_no_queda_sin_administrador(self):
        admin = self._cliente(self.admin)
        resp = admin.patch(f"/api/usuarios/{self.admin.id}/", {"rol": "TERNERERO"}, format="json")
        self.assertEqual(resp.status_code, status.HTTP_400_BAD_REQUEST)
        resp = admin.post("/api/usuarios/", {"email": "x", "rol": "TERNERERO"}, format="json")
        self.assertEqual(resp.status_code, status.HTTP_400_BAD_REQUEST)

    def test_desactivado_pierde_acceso_de_inmediato(self):
        cliente = self._cliente(self.ternerero)
        self.ternerero.activo = False
        self.ternerero.save()
        self.assertEqual(cliente.get("/api/telemetria/sync/").status_code, status.HTTP_401_UNAUTHORIZED)

    @patch("sensores.firebase_service.FirebaseService._leer_desde_recibido", side_effect=Exception("sin indice"))
    @patch("sensores.firebase_service.FirebaseService._leer_crudos")
    def test_sync_por_rol(self, mock_crudos, _mock_indice):
        mock_crudos.return_value = {
            "a": {"dispositivo": "N1", "corral_id": 1, "mediciones": {"temperatura_c": 12}, "recibido_ms": 1000},
            "b": {"dispositivo": "N3", "corral_id": 3, "mediciones": {"temperatura_c": 13}, "recibido_ms": 2000},
        }
        self.assertEqual(self._cliente(self.lechero).get("/api/telemetria/sync/").status_code,
                         status.HTTP_403_FORBIDDEN)
        resp = self._cliente(self.ternerero).get("/api/telemetria/sync/")
        self.assertEqual([l["id"] for l in resp.data["lecturas"]], ["a", "b"])
        with self.settings(CORRALES_MATERNIDAD=[3]):
            Rol.objects.create(nombre="OPERADOR")
            self.ternerero.rol = Rol.objects.get(nombre="OPERADOR")
            self.ternerero.save()
            self.assertEqual(self._cliente(self.ternerero).get("/api/telemetria/sync/").status_code,
                             status.HTTP_403_FORBIDDEN)


from .indices import (  # noqa: E402
    calcular_indices,
    calcular_ith,
    indices_pendientes,
    indice_confort_termico,
    indice_riesgo_patogenos,
    temperatura_critica_inferior,
)
from .authentication import generar_tokens_para_usuario  # noqa: E402


class IndicesSaludTernerosTests(TestCase):
    """Índices de marco teórico: se activan según los sensores presentes."""

    def test_ith_ecuacion_nrc_y_niveles(self):
        self.assertAlmostEqual(calcular_ith(25, 60), 72.82, places=2)
        self.assertAlmostEqual(calcular_ith(20, 50), 65.25, places=2)
        niveles = {i["id"]: i["nivel"] for i in calcular_indices({"temperatura_c": 25, "humedad_pct": 60})}
        self.assertEqual(niveles["ith"], "RIESGO")
        niveles = {i["id"]: i["nivel"] for i in calcular_indices({"temperatura_c": 20, "humedad_pct": 50})}
        self.assertEqual(niveles["ith"], "OPTIMO")

    def test_indices_se_activan_solo_con_sensores_necesarios(self):
        ids = {i["id"] for i in calcular_indices({"temperatura_c": 18})}
        self.assertEqual(ids, {"confort_termico"})
        ids = {i["id"] for i in calcular_indices({"temperatura_c": 18, "humedad_pct": 60})}
        self.assertEqual(ids, {"ith", "confort_termico", "riesgo_patogenos"})
        ids = {i["id"] for i in calcular_indices({"nh3_ppm": 12, "ruido_db": 90, "co2_ppm": 900})}
        self.assertEqual(ids, {"amoniaco", "confort_acustico", "co2"})
        pendientes = {p["id"]: p["faltan"] for p in indices_pendientes({"temperatura_c": 18})}
        self.assertEqual(pendientes["ith"], ["humedad_pct"])
        self.assertEqual(pendientes["amoniaco"], ["nh3_ppm"])

    def test_confort_termico_por_edad_y_aire(self):
        self.assertEqual(temperatura_critica_inferior(10), 15.0)
        self.assertEqual(temperatura_critica_inferior(40), 10.0)
        self.assertAlmostEqual(temperatura_critica_inferior(0, 0.2), 9.0)
        self.assertAlmostEqual(temperatura_critica_inferior(0, 2.0), 17.0)
        r = indice_confort_termico({"temperatura_c": 8.0}, edad_dias=14)
        self.assertEqual(r["nivel"], "RIESGO")
        self.assertIn("100 g", r["recomendacion"])

    def test_riesgo_patogenos_frio_y_saturado(self):
        r = indice_riesgo_patogenos({"temperatura_c": 10.0, "humedad_pct": 95.0}, edad_dias=14)
        self.assertEqual(r["valor"], 75)
        self.assertEqual(r["nivel"], "PELIGRO")
        r = indice_riesgo_patogenos({"temperatura_c": 18.0, "humedad_pct": 55.0}, edad_dias=14)
        self.assertEqual(r["nivel"], "OPTIMO")

    def test_validador_acepta_sensores_modulares_y_formato_antiguo(self):
        nuevo = validar_registro_telemetria("1764770000_WEMOS", {
            "dispositivo": "WEMOS-D1-01",
            "corral_id": 1,
            "timestamp": "2026-12-03T14:00:00Z",
            "recibido_ms": 1764770400000,
            "mediciones": {"temperatura_c": 9.0, "luz_pct": 40, "sensor_desconocido": 1},
        })
        self.assertIsNotNone(nuevo)
        self.assertEqual(nuevo["mediciones"], {"temperatura_c": 9.0, "luz_pct": 40.0})
        self.assertIsNone(nuevo["humedad_ambiente_pct"])
        self.assertEqual({i["id"] for i in nuevo["indices"]}, {"confort_termico", "iluminacion"})
        self.assertEqual(nuevo["recibido_ms"], 1764770400000)

        antiguo = validar_registro_telemetria("-Pabc", {
            "dispositivo": {"node_id": "WEMOS-D1-01"},
            "lecturas_crudas": {"temperatura_celsius": 21.5, "humedad_ambiente_pct": 70},
            "marcas_tiempo": {"timestamp": 1764770400000},
        })
        self.assertEqual(antiguo["dispositivo"], "WEMOS-D1-01")
        self.assertEqual(antiguo["timestamp"], "2025-12-03T14:00:00Z")
        self.assertIn("ith", {i["id"] for i in antiguo["indices"]})

        self.assertIsNone(validar_registro_telemetria("x", {"dispositivo": "N", "mediciones": {"co2_ppm": -5}}))
        self.assertIsNone(validar_registro_telemetria("x", {"dispositivo": "N", "mediciones": {}}))


class TelemetriaSyncTests(TestCase):
    """Endpoint incremental para la app Offline-First."""

    CRUDOS = {
        "a": {"dispositivo": "N1", "mediciones": {"temperatura_c": 12}, "recibido_ms": 1000},
        "b": {"dispositivo": "N1", "mediciones": {"temperatura_c": 13, "humedad_pct": 80}, "recibido_ms": 3000},
        "c": {"dispositivo": "N1", "mediciones": {"temperatura_c": 14}, "recibido_ms": 2000,
              "meta": {"retrasado": True}},
        "d": {"dispositivo": "N1", "mediciones": {"temperatura_c": 999}, "recibido_ms": 4000},
    }

    def setUp(self):
        cache.clear()
        rol = Rol.objects.create(nombre="TERNERERO")
        usuario = Usuario.objects.create(rol=rol, nombre="Ana", email="ana@example.com", password_hash="x")
        self.client = APIClient()
        self.client.credentials(HTTP_AUTHORIZATION="Bearer " + generar_tokens_para_usuario(usuario)["access"])

    def test_salud_es_publica(self):
        resp = APIClient().get("/api/salud/")
        self.assertEqual(resp.status_code, status.HTTP_200_OK)
        self.assertIn("servidor_ms", resp.data)

    def test_sync_requiere_autenticacion(self):
        self.assertEqual(APIClient().get("/api/telemetria/sync/").status_code, status.HTTP_401_UNAUTHORIZED)

    @patch("sensores.firebase_service.FirebaseService._leer_desde_recibido", side_effect=Exception("Index not defined"))
    @patch("sensores.firebase_service.FirebaseService._leer_crudos")
    def test_sync_filtra_por_hora_de_llegada_y_ordena(self, mock_crudos, _mock_indice):
        mock_crudos.return_value = self.CRUDOS
        resp = self.client.get("/api/telemetria/sync/?desde_ms=1000")
        self.assertEqual(resp.status_code, status.HTTP_200_OK)
        self.assertEqual([l["id"] for l in resp.data["lecturas"]], ["c", "b"])
        self.assertTrue(resp.data["lecturas"][0]["retrasado"])
        self.assertEqual(resp.data["cursor"], 3000)

    def test_sync_rechaza_cursor_invalido(self):
        self.assertEqual(self.client.get("/api/telemetria/sync/?desde_ms=abc").status_code, status.HTTP_400_BAD_REQUEST)

    def test_catalogo_lista_variables_e_indices(self):
        resp = self.client.get("/api/indices/catalogo/")
        self.assertEqual(resp.status_code, status.HTTP_200_OK)
        self.assertIn("nh3_ppm", resp.data["variables"])
        self.assertIn("ith", [i["id"] for i in resp.data["indices"]])


class SesionesYConfiguracionTests(TestCase):
    """Rotación de tokens con lista negra, cierre de sesión y configuración de corrales por rol."""

    def setUp(self):
        cache.clear()
        self.vet = Usuario.objects.create(rol=Rol.objects.create(nombre="VETERINARIO"), nombre="Vera",
                                          email="vera@example.com", password_hash="x")
        self.ternerero = Usuario.objects.create(rol=Rol.objects.create(nombre="TERNERERO"), nombre="Tere",
                                                email="tere@example.com", password_hash="x")

    def _cliente(self, usuario):
        c = APIClient()
        c.credentials(HTTP_AUTHORIZATION="Bearer " + generar_tokens_para_usuario(usuario)["access"])
        return c

    def test_refresh_usado_no_sirve_dos_veces(self):
        refresh = generar_tokens_para_usuario(self.vet)["refresh"]
        primero = APIClient().post("/api/auth/token/refresh/", {"refresh": refresh}, format="json")
        self.assertEqual(primero.status_code, status.HTTP_200_OK)
        segundo = APIClient().post("/api/auth/token/refresh/", {"refresh": refresh}, format="json")
        self.assertEqual(segundo.status_code, status.HTTP_401_UNAUTHORIZED)

    def test_logout_invalida_el_refresh(self):
        refresh = generar_tokens_para_usuario(self.vet)["refresh"]
        self.assertEqual(APIClient().post("/api/auth/logout/", {"refresh": refresh}, format="json").status_code,
                         status.HTTP_200_OK)
        self.assertEqual(APIClient().post("/api/auth/token/refresh/", {"refresh": refresh}, format="json").status_code,
                         status.HTTP_401_UNAUTHORIZED)

    def test_configuracion_de_corrales_por_rol(self):
        url = "/api/corrales/2/configuracion/"
        self.assertEqual(self._cliente(self.ternerero).put(url, {"edad_dias": 40}, format="json").status_code,
                         status.HTTP_403_FORBIDDEN)
        resp = self._cliente(self.vet).put(url, {"edad_dias": 40}, format="json")
        self.assertEqual(resp.status_code, status.HTTP_200_OK)
        self.assertEqual(resp.data["actualizado_por"], "vera@example.com")
        self.assertEqual(self._cliente(self.vet).put(url, {"edad_dias": 999}, format="json").status_code,
                         status.HTTP_400_BAD_REQUEST)
        lista = self._cliente(self.ternerero).get("/api/corrales/configuracion/")
        self.assertEqual(lista.status_code, status.HTTP_200_OK)
        self.assertEqual(lista.data[0]["edad_dias"], 40)

    def test_documentacion_api_solo_administradores(self):
        self.assertEqual(self._cliente(self.ternerero).get("/api/schema/").status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self._cliente(self.vet).get("/api/schema/").status_code, status.HTTP_200_OK)


class EstadoCamaTests(TestCase):
    """HU-002 camas calientes: índice de la cama solo con sensor en la paja."""

    def test_estado_cama_niveles_y_activacion(self):
        ids = {i["id"] for i in calcular_indices({"temperatura_c": 15, "humedad_pct": 70})}
        self.assertNotIn("estado_cama", ids)
        niveles = {v: {i["id"]: i["nivel"] for i in calcular_indices({"humedad_cama_pct": v})}["estado_cama"]
                   for v in (50, 65, 80)}
        self.assertEqual(niveles, {50: "OPTIMO", 65: "ATENCION", 80: "RIESGO"})


@override_settings(IOT_API_KEY="clave-de-prueba-iot")
class IngestaIoTAutorizacionTests(TestCase):
    """/api/iot/ingesta/: solo dispositivos con X-API-Key o usuarios ADMINISTRADOR/VETERINARIO."""

    URL = "/api/iot/ingesta/"

    def setUp(self):
        cache.clear()
        self.sensor = Sensor.objects.create(ubicacion="Ternerera Corral 1", tipo="TEMPERATURA", estado="ACTIVO")
        self.cuerpo = {"sensor_id": self.sensor.id, "valor": 15.0, "unidad": "°C"}
        self.cliente = APIClient()

    def test_sin_credenciales_se_rechaza(self):
        resp = self.cliente.post(self.URL, self.cuerpo, format="json")
        self.assertIn(resp.status_code, [status.HTTP_401_UNAUTHORIZED, status.HTTP_403_FORBIDDEN])

    def test_clave_incorrecta_se_rechaza(self):
        resp = self.cliente.post(self.URL, self.cuerpo, format="json", HTTP_X_API_KEY="otra-clave")
        self.assertIn(resp.status_code, [status.HTTP_401_UNAUTHORIZED, status.HTTP_403_FORBIDDEN])

    @patch("sensores.firebase_service.FirebaseService.publicar_telemetria", return_value={"id": "-Mock"})
    @patch("sensores.firebase_service.FirebaseService.publicar_alerta", return_value="-MockAlert")
    @patch("sensores.firebase_service.FirebaseService.obtener_ultima_lectura", return_value=MOCK_TELEMETRIA_RECORDS[0])
    def test_dispositivo_con_clave_correcta_puede_enviar(self, _m1, _m2, _m3):
        resp = self.cliente.post(self.URL, self.cuerpo, format="json", HTTP_X_API_KEY="clave-de-prueba-iot")
        self.assertEqual(resp.status_code, status.HTTP_201_CREATED)

    def test_sensor_inactivo_no_acepta_lecturas(self):
        inactivo = Sensor.objects.create(ubicacion="Ternerera Corral 2", tipo="TEMPERATURA", estado="INACTIVO")
        resp = self.cliente.post(
            self.URL, {**self.cuerpo, "sensor_id": inactivo.id}, format="json", HTTP_X_API_KEY="clave-de-prueba-iot")
        self.assertEqual(resp.status_code, status.HTTP_403_FORBIDDEN)

    def test_unidad_distinta_a_la_del_sensor_se_rechaza(self):
        resp = self.cliente.post(
            self.URL, {**self.cuerpo, "unidad": "%"}, format="json", HTTP_X_API_KEY="clave-de-prueba-iot")
        self.assertEqual(resp.status_code, status.HTTP_400_BAD_REQUEST)

class IndiceBarroTests(TestCase):
    """Índice de liquidez de Atterberg: solo existe con el sensor de agua del suelo."""

    def test_barro_espera_el_sensor_de_agua(self):
        ids = {i["id"] for i in calcular_indices({"temperatura_c": 15, "humedad_pct": 70})}
        self.assertNotIn("barro", ids)
        pendientes = {p["id"]: p["faltan"] for p in indices_pendientes({"temperatura_c": 15})}
        self.assertEqual(pendientes["barro"], ["humedad_suelo_pct"])

    def test_barro_niveles_segun_limites_de_atterberg(self):
        # LL = 40 %, LP = 20 %: IL = (w - 20) / 20
        niveles = {w: {i["id"]: i for i in calcular_indices({"humedad_suelo_pct": w})}["barro"]
                   for w in (18, 26, 32, 45)}
        self.assertEqual({w: r["nivel"] for w, r in niveles.items()},
                         {18: "OPTIMO", 26: "ATENCION", 32: "RIESGO", 45: "PELIGRO"})
        self.assertAlmostEqual(niveles[32]["valor"], 0.6, places=2)


class ReportesAmbientalesTests(TestCase):
    """Consolidación por hora, disponibilidad según cobertura y permisos del reporte."""

    def setUp(self):
        cache.clear()
        from datetime import timedelta
        from .reportes import acumular_lecturas
        self.timedelta = timedelta
        self.acumular = acumular_lecturas
        roles = {n: Rol.objects.create(nombre=n) for n in ["ADMINISTRADOR", "TERNERERO"]}
        self.admin = Usuario.objects.create(rol=roles["ADMINISTRADOR"], nombre="A", email="a@example.com",
                                            password_hash="x")
        self.ternerero = Usuario.objects.create(rol=roles["TERNERERO"], nombre="T", email="t@example.com",
                                                password_hash="x")
        # Evita llamar a Firebase: la consolidación previa al reporte no hace nada en las pruebas.
        p = patch("sensores.reportes.consolidar_si_corresponde", return_value=None)
        p.start()
        self.addCleanup(p.stop)

    def _cliente(self, usuario):
        c = APIClient()
        c.credentials(HTTP_AUTHORIZATION="Bearer " + generar_tokens_para_usuario(usuario)["access"])
        return c

    def _lectura(self, hace, corral=2, temp=20.0, hum=60.0, nivel="OPTIMO", ith=None):
        ms = int((timezone.now() - hace).timestamp() * 1000)
        indices = [{"id": "ith", "valor": ith}] if ith is not None else []
        return {"corral_id": corral, "medido_ms": ms, "recibido_ms": ms, "mediciones":
                {"temperatura_c": temp, "humedad_pct": hum}, "indices": indices, "nivel_general": nivel}

    def test_acumula_min_max_promedio_por_hora(self):
        from .models import ResumenAmbientalHora, ResumenNivelHora
        base = self.timedelta(hours=3)
        self.acumular([self._lectura(base, temp=10.0, ith=60), self._lectura(base, temp=20.0, nivel="RIESGO")])
        self.acumular([self._lectura(base, temp=30.0)])  # una segunda pasada suma, no reemplaza
        fila = ResumenAmbientalHora.objects.get(variable="temperatura_c")
        self.assertEqual((fila.n, fila.minimo, fila.maximo, fila.suma), (3, 10.0, 30.0, 60.0))
        self.assertTrue(ResumenAmbientalHora.objects.filter(variable="ith").exists())
        niv = ResumenNivelHora.objects.get()
        self.assertEqual((niv.optimo, niv.riesgo), (2, 1))

    def test_periodos_solo_si_los_datos_los_cubren(self):
        from .reportes import disponibilidad
        self.acumular([self._lectura(self.timedelta(days=9)), self._lectura(self.timedelta(hours=1))])
        estado = {p["id"]: p["disponible"] for p in disponibilidad(None)["periodos"]}
        self.assertEqual(estado, {"dia": True, "semana": True, "mes": False, "anio": False})
        vacio = disponibilidad([99])["periodos"]
        self.assertFalse(any(p["disponible"] for p in vacio))

    def test_endpoint_permisos_cobertura_y_csv(self):
        self.acumular([self._lectura(self.timedelta(days=8), temp=25.0),  # fuera de la semana, pero la cubre
                       self._lectura(self.timedelta(days=2), temp=31.0, hum=70.0, ith=82.0, nivel="PELIGRO"),
                       self._lectura(self.timedelta(hours=2), temp=18.0)])
        url = "/api/reportes/ambientales/"
        self.assertEqual(self._cliente(self.ternerero).get(url, {"periodo": "dia"}).status_code,
                         status.HTTP_403_FORBIDDEN)
        admin = self._cliente(self.admin)
        disp = admin.get(url + "disponibles/").json()
        self.assertEqual(disp["corrales_con_datos"], [2])
        self.assertEqual(admin.get(url, {"periodo": "mes"}).status_code, status.HTTP_409_CONFLICT)
        self.assertEqual(admin.get(url, {"periodo": "otro"}).status_code, status.HTTP_400_BAD_REQUEST)
        rep = admin.get(url, {"periodo": "semana", "corral": "2"}).json()
        temp = next(v for v in rep["variables"] if v["clave"] == "temperatura_c")
        self.assertEqual((temp["min"], temp["max"], temp["lecturas"]), (18.0, 31.0, 2))
        self.assertEqual(rep["niveles"]["PELIGRO"]["lecturas"], 1)
        self.assertTrue(any("78" in h["texto"] for h in rep["hallazgos"]))
        csv_resp = admin.get(url, {"periodo": "semana", "formato": "csv"})
        self.assertEqual(csv_resp.status_code, status.HTTP_200_OK)
        self.assertIn("text/csv", csv_resp["Content-Type"])
        self.assertIn("Temperatura del aire", csv_resp.content.decode("utf-8-sig"))


class RolesYVistasTests(TestCase):
    """RBAC: permisos por rol, gesti├│n de usuarios y corral de maternidad."""

    def setUp(self):
        from django.contrib.auth.hashers import make_password
        from .authentication import generar_tokens_para_usuario
        cache.clear()
        self.clientes = {}
        self.usuarios = {}
        for rol in ("ADMINISTRADOR", "VETERINARIO", "PARTERO", "LECHERO"):
            r, _ = Rol.objects.get_or_create(nombre=rol)
            u = Usuario.objects.create(email=f"{rol.lower()}@test.cl", nombre=rol.title(), rol=r,
                                       activo=True, password_hash=make_password(None))
            cli = APIClient()
            cli.credentials(HTTP_AUTHORIZATION=f"Bearer {generar_tokens_para_usuario(u)['access']}")
            self.clientes[rol], self.usuarios[rol] = cli, u

    def test_permisos_por_rol(self):
        p = construir_permisos_rol
        self.assertTrue(p("ADMINISTRADOR")["gestionar_usuarios"])
        for rol in ("VETERINARIO", "PARTERO", "TERNERERO", "LECHERO"):
            self.assertFalse(p(rol)["gestionar_usuarios"], rol)
        self.assertTrue(p("VETERINARIO")["editar_umbrales"])
        self.assertFalse(p("PARTERO")["editar_umbrales"])
        self.assertTrue(p("PARTERO")["ver_indices"] and p("PARTERO")["ver_maternidad"])
        self.assertFalse(p("LECHERO")["ver_indices"] or p("LECHERO")["recibir_alertas"] or p("LECHERO")["ver_maternidad"])

    def test_solo_admin_gestiona_usuarios(self):
        self.assertEqual(self.clientes["ADMINISTRADOR"].get("/api/usuarios/").status_code, 200)
        for rol in ("VETERINARIO", "PARTERO", "LECHERO"):
            self.assertEqual(self.clientes[rol].get("/api/usuarios/").status_code, 403, rol)
        self.assertEqual(APIClient().get("/api/usuarios/").status_code, 401)

    def test_admin_autoriza_y_cambia_rol(self):
        adm = self.clientes["ADMINISTRADOR"]
        r = adm.post("/api/usuarios/", {"email": "Nuevo@Test.cl", "nombre": "Nuevo", "rol": "partero"}, format="json")
        self.assertEqual(r.status_code, 201, r.data)
        uid = r.data["id"]
        self.assertEqual(adm.post("/api/usuarios/", {"email": "x@test.cl", "rol": "INVENTADO"}, format="json").status_code, 400)
        r = adm.patch(f"/api/usuarios/{uid}/", {"rol": "VETERINARIO"}, format="json")
        self.assertEqual(r.status_code, 200)
        self.assertEqual(Usuario.objects.get(id=uid).rol.nombre, "VETERINARIO")

    def test_admin_no_puede_quitarse_el_acceso(self):
        adm = self.clientes["ADMINISTRADOR"]
        r = adm.patch(f"/api/usuarios/{self.usuarios['ADMINISTRADOR'].id}/", {"activo": False}, format="json")
        self.assertEqual(r.status_code, 400)

    def test_lechero_no_ve_corral_de_maternidad(self):
        con_maternidad = [{"id": 1}, {"id": 3}, {"id": 5}]
        with self.settings(CORRALES_MATERNIDAD=[3]), \
                patch("sensores.views.FirebaseService") as fb:
            fb.return_value.obtener_estado_corrales.return_value = list(con_maternidad)
            ids_admin = [c["id"] for c in self.clientes["ADMINISTRADOR"].get("/api/corrales/").data["corrales"]]
            ids_lechero = [c["id"] for c in self.clientes["LECHERO"].get("/api/corrales/").data["corrales"]]
            self.assertIn(3, ids_admin)
            self.assertNotIn(3, ids_lechero)
            self.assertEqual(self.clientes["LECHERO"].get("/api/corrales/3/historial/").status_code, 403)
