"""
Permisos basados en roles (RBAC) para los endpoints de MoncoDairy.
"""

import hmac

from django.conf import settings
from rest_framework import permissions


def TienePermiso(nombre: str):
    """
    Permiso de DRF a partir del mapa rol -> permisos (construir_permisos_rol).
    El rol se lee de la base de datos en cada petición, así un cambio de rol o una
    desactivación rige de inmediato en el servidor.
    Uso: permission_classes = [TienePermiso('gestionar_usuarios')]
    """

    class _TienePermiso(permissions.BasePermission):
        message = f"Tu rol no tiene permiso para esta acción ({nombre})."

        def has_permission(self, request, view):
            user = request.user
            if not user or not user.is_authenticated:
                return False
            if getattr(user, 'is_superuser', False):
                return True
            return bool(getattr(user, 'permisos', {}).get(nombre))

    _TienePermiso.__name__ = f"TienePermiso_{nombre}"
    return _TienePermiso


class EsDispositivoIoTAutorizado(permissions.BasePermission):
    """
    Ingesta IoT: acepta (a) un dispositivo con la cabecera `X-API-Key` igual a
    `IOT_API_KEY` (comparacion en tiempo constante) o (b) un usuario autenticado
    con rol ADMINISTRADOR o VETERINARIO. Cualquier otro rol (p. ej. TERNERERO)
    queda rechazado.
    """
    message = "Dispositivo o usuario no autorizado para enviar lecturas."

    def has_permission(self, request, view):
        clave = getattr(settings, 'IOT_API_KEY', '') or ''
        enviada = request.META.get('HTTP_X_API_KEY', '')
        if clave and enviada and hmac.compare_digest(enviada.encode(), clave.encode()):
            return True
        user = request.user
        if not user or not user.is_authenticated:
            return False
        if getattr(user, 'is_superuser', False):
            return True
        return getattr(user, 'rol_nombre', '').upper() in ('ADMINISTRADOR', 'VETERINARIO')


class EsAdministradorOVeterinario(permissions.BasePermission):
    """
    Permite el acceso exclusivamente a usuarios con rol ADMINISTRADOR o VETERINARIO,
    o superusuarios de Django.
    """
    message = "Se requieren permisos de Administrador o Veterinario para realizar esta acción."

    def has_permission(self, request, view):
        user = request.user
        if not user or not user.is_authenticated:
            return False
        if getattr(user, 'is_superuser', False) or getattr(user, 'is_staff', False):
            return True
        rol = getattr(user, 'rol_nombre', '').upper()
        return rol in ['ADMINISTRADOR', 'VETERINARIO']


class PermisoRegistroUsuario(permissions.BasePermission):
    """
    Exige rol ADMINISTRADOR para registrar nuevos usuarios, salvo durante el
    bootstrapping inicial cuando aún no existen usuarios en la base de datos.
    """
    message = "Solo un Administrador autenticado puede registrar nuevos usuarios."

    def has_permission(self, request, view):
        from .models import Usuario
        user = request.user
        if user and user.is_authenticated:
            if getattr(user, 'is_superuser', False):
                return True
            if getattr(user, 'rol_nombre', '').upper() == 'ADMINISTRADOR':
                return True
        # Permitir bootstrapping únicamente si no hay ningún usuario registrado aún
        return not Usuario.objects.exists()
