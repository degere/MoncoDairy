from django.urls import path
from .views import (
    AlertaDetailAPIView,
    AlertasAPIView,
    ConfiguracionCorralDetalleAPIView,
    ConfiguracionCorralesAPIView,
    LogoutAPIView,
    CatalogoIndicesAPIView,
    CorralesEstadoAPIView,
    FirebaseLoginAPIView,
    CorralHistorialAPIView,
    IngestaIoTAPIView,
    LoginPINAPIView,
    RefreshTokenPINAPIView,
    RegistroUsuarioPINAPIView,
    ReporteAmbientalAPIView,
    ReportesDisponiblesAPIView,
    RolesListCreateAPIView,
    SaludServidorAPIView,
    SensoresListCreateAPIView,
    UsuarioAutorizadoDetalleAPIView,
    UsuariosAutorizadosAPIView,
    SincronizarFirebaseAPIView,
    TelemetriaFirebaseAPIView,
    TelemetriaSyncAPIView,
    UltimaTelemetriaFirebaseAPIView,
    VerificacionRFIDOrdeñaAPIView,
)

urlpatterns = [
    # Endpoints de Telemetría y Sincronización con Firebase Realtime Database
    path('api/telemetria/', TelemetriaFirebaseAPIView.as_view(), name='telemetria-firebase'),
    path('api/telemetria/sync/', TelemetriaSyncAPIView.as_view(), name='telemetria-sync'),
    path('api/indices/catalogo/', CatalogoIndicesAPIView.as_view(), name='indices-catalogo'),
    path('api/salud/', SaludServidorAPIView.as_view(), name='salud-servidor'),
    path('api/telemetria/ultima/', UltimaTelemetriaFirebaseAPIView.as_view(), name='telemetria-ultima'),
    path('api/firebase/sincronizar/', SincronizarFirebaseAPIView.as_view(), name='firebase-sincronizar'),

    # Reportes ambientales (administrador)
    path('api/reportes/ambientales/', ReporteAmbientalAPIView.as_view(), name='reporte-ambiental'),
    path('api/reportes/ambientales/disponibles/', ReportesDisponiblesAPIView.as_view(), name='reportes-disponibles'),

    # Endpoints de Corrales, Sensores y Alertas Sanitarias
    path('api/corrales/', CorralesEstadoAPIView.as_view(), name='corrales-estado'),
    path('api/corrales/configuracion/', ConfiguracionCorralesAPIView.as_view(), name='corrales-configuracion'),
    path('api/corrales/<int:corral_id>/configuracion/', ConfiguracionCorralDetalleAPIView.as_view(), name='corral-configuracion'),
    path('api/corrales/<int:corral_id>/historial/', CorralHistorialAPIView.as_view(), name='corral-historial'),
    path('api/sensores/', SensoresListCreateAPIView.as_view(), name='sensores-list-create'),
    path('api/alertas/', AlertasAPIView.as_view(), name='alertas-list'),
    path('api/alertas/<int:alerta_id>/', AlertaDetailAPIView.as_view(), name='alerta-detail'),

    # Endpoints IoT y RFID Ordeña
    path('api/iot/ingesta/', IngestaIoTAPIView.as_view(), name='ingesta-iot'),
    path('api/ordeña/rfid/', VerificacionRFIDOrdeñaAPIView.as_view(), name='verificacion-rfid-ordena'),
    path('api/ordena/rfid/', VerificacionRFIDOrdeñaAPIView.as_view(), name='verificacion-rfid-ordena-ascii'),

    # Endpoints Autenticación PIN + JWT y Roles RBAC
    path('api/auth/login-pin/', LoginPINAPIView.as_view(), name='login-pin'),
    path('api/auth/firebase/', FirebaseLoginAPIView.as_view(), name='login-firebase'),
    path('api/auth/registro-pin/', RegistroUsuarioPINAPIView.as_view(), name='registro-pin'),
    path('api/auth/logout/', LogoutAPIView.as_view(), name='logout'),
    path('api/auth/token/refresh/', RefreshTokenPINAPIView.as_view(), name='token-refresh'),
    path('api/usuarios/', UsuariosAutorizadosAPIView.as_view(), name='usuarios-autorizados'),
    path('api/usuarios/<int:usuario_id>/', UsuarioAutorizadoDetalleAPIView.as_view(), name='usuario-autorizado'),
    path('api/auth/roles/', RolesListCreateAPIView.as_view(), name='roles-list-create'),
]
