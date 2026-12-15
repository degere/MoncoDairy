"""
Autoriza (o desactiva) un correo para ingresar a la app con Google.
Se usa una vez para crear el primer administrador; después se gestiona desde la app
(Ajustes -> Usuarios).

    python manage.py autorizar_correo admin@gmail.com --nombre "Admin" --rol ADMINISTRADOR
    python manage.py autorizar_correo ana@gmail.com --desactivar
"""
from django.contrib.auth.hashers import make_password
from django.core.management.base import BaseCommand, CommandError

from sensores.authentication import ROLES_VALIDOS
from sensores.models import Rol, Usuario


class Command(BaseCommand):
    help = "Autoriza (o desactiva) un correo para ingresar a la app con Google."

    def add_arguments(self, parser):
        parser.add_argument("email")
        parser.add_argument("--nombre", default="")
        parser.add_argument("--rol", default="TERNERERO", help=", ".join(sorted(ROLES_VALIDOS)))
        parser.add_argument("--desactivar", action="store_true")

    def handle(self, *args, **opts):
        email = opts["email"].strip().lower()
        rol_nombre = opts["rol"].strip().upper()
        if "@" not in email:
            raise CommandError("Correo no válido.")
        if rol_nombre not in ROLES_VALIDOS:
            raise CommandError(f"Rol no válido. Usa uno de: {', '.join(sorted(ROLES_VALIDOS))}")

        rol, _ = Rol.objects.get_or_create(nombre=rol_nombre)
        usuario = Usuario.objects.filter(email__iexact=email).first()
        nombre = opts["nombre"] or (usuario.nombre if usuario else email.split("@")[0])
        if usuario is None:
            usuario = Usuario.objects.create(email=email, nombre=nombre, rol=rol,
                                             activo=not opts["desactivar"], password_hash=make_password(None))
        else:
            usuario.nombre, usuario.rol, usuario.activo = nombre, rol, not opts["desactivar"]
            usuario.save(update_fields=["nombre", "rol", "activo"])
        estado = "desactivado" if opts["desactivar"] else "autorizado"
        self.stdout.write(self.style.SUCCESS(f"{usuario.email} {estado} con rol {rol.nombre}."))
