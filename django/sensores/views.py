import logging
import time

from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import extend_schema
from django.conf import settings
from django.contrib.auth.hashers import check_password, make_password
from django.utils import timezone
from google.auth.transport import requests as google_requests
from google.oauth2 import id_token as google_id_token
from rest_framework import permissions, serializers, status
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView
from rest_framework_simplejwt.exceptions import TokenError
from rest_framework_simplejwt.tokens import RefreshToken

from .authentication import ROLES_VALIDOS, construir_permisos_rol, generar_tokens_para_usuario  # noqa: F401
from .firebase_service import (
    FirebaseService,
    TEMP_MAX_FISICO_TERNERERA,
    TEMP_MIN_FISICO_TERNERERA,
    HUM_MAX_SENSOR,
    HUM_MIN_SENSOR,
    evaluar_riesgos_sanitarios,
)
from .indices import INDICES, VARIABLES
from .models import ConfiguracionCorral
from .models import Alerta, Animal, CollarRfid, LecturaSensor, Rol, Sensor, Tratamiento, Usuario
from .permissions import EsAdministradorOVeterinario, EsDispositivoIoTAutorizado, PermisoRegistroUsuario, TienePermiso
from .serializers import (
    AlertaSerializer,
    FirebaseLoginSerializer,
    IngestaIoTInputSerializer,
    LoginPINSerializer,
    RefreshTokenPINSerializer,
    RegistroUsuarioPINSerializer,
    RolSerializer,
    SensorSerializer,
    TelemetriaFirebaseInputSerializer,
    UsuarioAutorizadoInputSerializer,
    ConfiguracionCorralSerializer,
    LogoutSerializer,
    UsuarioSerializer,
    VerificacionRFIDInputSerializer,
)

logger = logging.getLogger(__name__)


class IngestaIoTAPIView(APIView):
    """
    Recibe lecturas IoT de temperatura (°C) y humedad (%), valida rangos físicos,
    almacena en la base de datos transaccional, evalúa el motor de alertas sanitarias
    para ternereras y publica/sincroniza los datos en Firebase Realtime Database (`/telemetria` y `/alertas`).
    """
    serializer_class = IngestaIoTInputSerializer
    permission_classes = [EsDispositivoIoTAutorizado]
    throttle_classes = [ScopedRateThrottle]
    throttle_scope = 'iot_ingesta'

    def post(self, request, *args, **kwargs):
        data = request.data
        sensor_id = data.get('sensor_id')
        valor = data.get('valor')
        unidad = data.get('unidad')  # '°C' o '%'
        dispositivo = str(data.get('dispositivo') or f'Sensor_{sensor_id or 1}').strip()[:64]

        try:
            corral_id = int(data.get('corral_id', 1))
            if not (1 <= corral_id <= 100):
                return Response(
                    {"error": "El ID de corral debe estar entre 1 y 100."},
                    status=status.HTTP_400_BAD_REQUEST,
                )
        except (TypeError, ValueError):
            return Response(
                {"error": "El ID de corral debe ser un entero válido."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        if not sensor_id or valor is None or not unidad:
            return Response(
                {"error": "Faltan parámetros obligatorios (sensor_id, valor, unidad)."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        try:
            sensor = Sensor.objects.get(id=sensor_id)
        except (Sensor.DoesNotExist, ValueError):
            return Response({"error": "El sensor especificado no existe."}, status=status.HTTP_404_NOT_FOUND)

        if str(sensor.estado).upper() != 'ACTIVO':
            return Response(
                {"error": "El sensor esta inactivo y no acepta lecturas."},
                status=status.HTTP_403_FORBIDDEN,
            )

        u_norm = str(unidad).strip().upper().replace('º', '°')
        unidad_esperada = {'TEMPERATURA': '°C', 'HUMEDAD': '%'}.get(str(sensor.tipo).upper())
        if u_norm not in ('°C', 'C', '%') or (unidad_esperada and u_norm.replace('°', '') != unidad_esperada.replace('°', '')):
            return Response(
                {"error": f"Unidad invalida para un sensor de {sensor.tipo}; se esperaba {unidad_esperada}."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        try:
            val_float = float(valor)
        except (TypeError, ValueError):
            return Response({"error": "El valor debe ser numérico."}, status=status.HTTP_400_BAD_REQUEST)

        # 1. Filtro de Rango Físico
        if not self._validar_rango_fisico(unidad, val_float):
            logger.warning("Lectura anómala descartada del sensor %s: %s %s", sensor_id, val_float, unidad)
            return Response(
                {"error": "Lectura fuera de rango físico real. Dato descartado."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        # 2. Guardar Lectura en BD Transaccional
        lectura = LecturaSensor.objects.create(
            sensor=sensor,
            valor=val_float,
            unidad=unidad,
            fecha_hora=timezone.now(),
        )

        # 3. Motor de Alertas Sanitarias Enfocado en Terneros + Publicación en Firebase
        alertas_generadas = self._evaluar_riesgo_terneros(sensor, lectura, val_float, unidad, dispositivo, corral_id)

        # 4. Sincronizar lectura con Firebase Realtime Database (/telemetria)
        firebase_sync = self._sincronizar_lectura_firebase(sensor, val_float, unidad, dispositivo, corral_id)

        return Response(
            {
                "status": "success",
                "mensaje": "Lectura de ternerera procesada y sincronizada con Firebase correctamente.",
                "lectura_id": lectura.id,
                "alertas_generadas": alertas_generadas,
                "firebase": firebase_sync,
            },
            status=status.HTTP_201_CREATED,
        )

    def _validar_rango_fisico(self, unidad: str, valor: float) -> bool:
        u = str(unidad).upper()
        if 'C' in u and not (TEMP_MIN_FISICO_TERNERERA <= valor <= TEMP_MAX_FISICO_TERNERERA):
            return False
        if '%' in u and not (HUM_MIN_SENSOR <= valor <= HUM_MAX_SENSOR):
            return False
        return ('C' in u) or ('%' in u)

    def _evaluar_riesgo_terneros(self, sensor, lectura, valor: float, unidad: str, dispositivo: str, corral_id: int) -> list[dict]:
        u = str(unidad).upper()
        temp = valor if 'C' in u else None
        hum = valor if '%' in u else None

        riesgos = evaluar_riesgos_sanitarios(temp, hum, ubicacion=sensor.ubicacion)
        fb = FirebaseService()
        alertas_creadas = []

        for r in riesgos:
            # Enfriamiento: no se duplica una alerta PENDIENTE del mismo sensor y tipo.
            if Alerta.objects.filter(sensor=sensor, tipo_alerta=r["tipo_alerta"], estado_lectura="PENDIENTE").exists():
                continue
            alerta = Alerta.objects.create(
                sensor=sensor,
                lectura_sensor=lectura,
                tipo_alerta=r["tipo_alerta"],
                nivel=r["nivel"],
                fecha_hora=timezone.now(),
                mensaje=r["mensaje"],
                estado_lectura="PENDIENTE",
            )
            fb_key = fb.publicar_alerta({
                **r,
                "sensor_id": sensor.id,
                "dispositivo": dispositivo,
                "corral_id": corral_id,
            })
            alertas_creadas.append({
                "id": alerta.id,
                "tipo_alerta": alerta.tipo_alerta,
                "nivel": alerta.nivel,
                "mensaje": alerta.mensaje,
                "firebase_alerta_id": fb_key,
            })

        return alertas_creadas

    def _sincronizar_lectura_firebase(self, sensor, valor: float, unidad: str, dispositivo: str, corral_id: int) -> dict:
        fb = FirebaseService()
        u = str(unidad).upper()
        try:
            ultima = fb.obtener_ultima_lectura(dispositivo=dispositivo) or fb.obtener_ultima_lectura()
            # Sin valores inventados: la magnitud no medida se toma de la ultima lectura real.
            if ultima is None:
                return {"sincronizado": False, "detalle": "Pendiente: falta la lectura de la otra magnitud."}
            temp_c = valor if 'C' in u else ultima["temperatura_celsius"]
            hum_pct = valor if '%' in u else ultima["humedad_ambiente_pct"]
            publicado = fb.publicar_telemetria(
                dispositivo=dispositivo,
                temperatura_celsius=temp_c,
                humedad_ambiente_pct=hum_pct,
                corral_id=corral_id,
            )
            return {"sincronizado": True, "registro_id": publicado["id"]}
        except Exception as exc:
            logger.warning("Lectura guardada en BD local pero diferida hacia Firebase: %s", exc)
            return {"sincronizado": False, "detalle": str(exc)}


class SaludServidorAPIView(APIView):
    """Chequeo liviano para que la app sepa si el servidor está alcanzable (Offline-First)."""
    permission_classes = [permissions.AllowAny]
    authentication_classes = []

    @extend_schema(responses=OpenApiTypes.OBJECT)
    def get(self, request, *args, **kwargs):
        return Response({"status": "ok", "servidor_ms": int(time.time() * 1000)}, status=status.HTTP_200_OK)


class TelemetriaSyncAPIView(APIView):
    """
    Sincronización incremental para la app (Offline-First).
    GET /api/telemetria/sync/?desde_ms=<cursor>
    Devuelve las lecturas llegadas después del cursor (hora de llegada al servidor),
    con sus mediciones e índices de salud. La app guarda `cursor` y lo envía la próxima vez.
    RBAC: requiere `ver_indices`; las lecturas de corrales de maternidad solo van a `ver_maternidad`.
    """
    permission_classes = [TienePermiso('ver_indices')]

    @extend_schema(responses=OpenApiTypes.OBJECT)
    def get(self, request, *args, **kwargs):
        try:
            desde_ms = max(0, int(request.query_params.get('desde_ms', '0')))
        except ValueError:
            return Response({"error": "desde_ms debe ser un entero (milisegundos)."}, status=status.HTTP_400_BAD_REQUEST)

        try:
            lecturas = FirebaseService().obtener_lecturas_desde(desde_ms)
        except Exception as exc:
            return Response(
                {"error": "No fue posible obtener la telemetría desde Firebase.", "detalle": str(exc)},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )

        cursor = max([desde_ms] + [l["recibido_ms"] or 0 for l in lecturas])
        permisos = getattr(request.user, 'permisos', {})
        if not getattr(request.user, 'is_superuser', False) and not permisos.get('ver_maternidad'):
            maternidad = set(getattr(settings, 'CORRALES_MATERNIDAD', []))
            lecturas = [l for l in lecturas if l["corral_id"] not in maternidad]
        return Response(
            {
                "status": "success",
                "servidor_ms": int(time.time() * 1000),
                "desde_ms": desde_ms,
                "cursor": cursor,
                "total": len(lecturas),
                "lecturas": lecturas,
            },
            status=status.HTTP_200_OK,
        )


class CatalogoIndicesAPIView(APIView):
    """Variables de sensores soportadas e índices que activa cada combinación."""

    @extend_schema(responses=OpenApiTypes.OBJECT)
    def get(self, request, *args, **kwargs):
        return Response(
            {
                "variables": VARIABLES,
                "indices": [
                    {"id": id_, "nombre": nombre, "requiere": list(requiere)}
                    for id_, nombre, requiere, _fn in INDICES
                ],
            },
            status=status.HTTP_200_OK,
        )


class TelemetriaFirebaseAPIView(APIView):
    """
    Maneja los datos de telemetría directamente desde y hacia Firebase Realtime Database (`/telemetria`)
    y los envía mediante la API validando rangos físicos y riesgos sanitarios.
    """
    serializer_class = TelemetriaFirebaseInputSerializer

    def get(self, request, *args, **kwargs):
        limit_raw = request.query_params.get('limit', '25')
        dispositivo = request.query_params.get('dispositivo')
        try:
            limit = max(1, min(int(limit_raw), 200))
        except ValueError:
            limit = 25

        fb = FirebaseService()
        try:
            registros = fb.obtener_telemetria(limit=limit, dispositivo=dispositivo)
        except Exception as exc:
            return Response(
                {"error": "No fue posible obtener la telemetría desde Firebase.", "detalle": str(exc)},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )

        return Response(
            {
                "status": "success",
                "proyecto_firebase": "appmoncopullisensores",
                "nodo": "telemetria",
                "total": len(registros),
                "datos": registros,
            },
            status=status.HTTP_200_OK,
        )

    def post(self, request, *args, **kwargs):
        serializer = TelemetriaFirebaseInputSerializer(data=request.data)
        if not serializer.is_valid():
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

        datos = serializer.validated_data
        fb = FirebaseService()
        try:
            publicado = fb.publicar_telemetria(
                dispositivo=datos['dispositivo'],
                temperatura_celsius=datos['temperatura_celsius'],
                humedad_ambiente_pct=datos['humedad_ambiente_pct'],
                corral_id=datos['corral_id'],
            )
            for alerta in publicado.get("alertas_detectadas", []):
                fb.publicar_alerta({
                    **alerta,
                    "dispositivo": datos['dispositivo'],
                    "corral_id": datos['corral_id'],
                })
        except Exception as exc:
            return Response(
                {"error": "No fue posible publicar la telemetría en Firebase.", "detalle": str(exc)},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )

        return Response(
            {
                "status": "success",
                "mensaje": "Telemetría publicada en Firebase Realtime Database correctamente.",
                "registro": publicado,
            },
            status=status.HTTP_201_CREATED,
        )


class UltimaTelemetriaFirebaseAPIView(APIView):
    """
    Obtiene el último registro válido en vivo desde `/telemetria` en Firebase Realtime Database.
    """
    serializer_class = serializers.Serializer

    def get(self, request, *args, **kwargs):
        dispositivo = request.query_params.get('dispositivo')
        fb = FirebaseService()
        try:
            ultima = fb.obtener_ultima_lectura(dispositivo=dispositivo)
        except Exception as exc:
            return Response(
                {"error": "Error al consultar la última lectura en Firebase.", "detalle": str(exc)},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )

        if ultima is None:
            return Response(
                {"status": "empty", "mensaje": "No se encontraron lecturas válidas en /telemetria."},
                status=status.HTTP_404_NOT_FOUND,
            )

        return Response(
            {
                "status": "success",
                "lectura": ultima,
            },
            status=status.HTTP_200_OK,
        )


class SincronizarFirebaseAPIView(APIView):
    """
    Sincroniza los registros recientes de `/telemetria` en Firebase Realtime Database
    con las tablas transaccionales de Django (`Sensor`, `LecturaSensor`, `Alerta`).
    """
    serializer_class = serializers.Serializer

    def post(self, request, *args, **kwargs):
        limit_raw = request.data.get('limit', 20)
        try:
            limit = max(1, min(int(limit_raw), 100))
        except (TypeError, ValueError):
            limit = 20

        fb = FirebaseService()
        try:
            resumen = fb.sincronizar_telemetria_con_bd(limit=limit)
        except Exception as exc:
            return Response(
                {"error": "Error al sincronizar datos desde Firebase.", "detalle": str(exc)},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )

        return Response(
            {
                "status": "success",
                "mensaje": "Sincronización entre Firebase y Django completada.",
                "resumen": resumen,
            },
            status=status.HTTP_200_OK,
        )


def _puede_ver_maternidad(request) -> bool:
    user = request.user
    return bool(getattr(user, 'is_superuser', False) or getattr(user, 'permisos', {}).get('ver_maternidad'))


class CorralesEstadoAPIView(APIView):
    """
    Envía mediante la API el estado de los corrales combinando los datos en vivo
    de Firebase Realtime Database (`/telemetria`).
    """
    serializer_class = serializers.Serializer

    def get(self, request, *args, **kwargs):
        fb = FirebaseService()
        corrales = fb.obtener_estado_corrales()
        # RBAC: el corral de maternidad solo lo ven los roles con ver_maternidad.
        if not _puede_ver_maternidad(request):
            corrales = [c for c in corrales if c.get('id') not in set(settings.CORRALES_MATERNIDAD)]
        return Response(
            {
                "status": "success",
                "total": len(corrales),
                "corrales": corrales,
            },
            status=status.HTTP_200_OK,
        )


class CorralHistorialAPIView(APIView):
    """
    Envía el historial de humedad y temperatura de un corral desde Firebase `/telemetria`.
    """
    serializer_class = serializers.Serializer

    def get(self, request, corral_id: int, *args, **kwargs):
        if not (1 <= corral_id <= 100):
            return Response({"error": "ID de corral fuera de rango."}, status=status.HTTP_400_BAD_REQUEST)
        if corral_id in set(settings.CORRALES_MATERNIDAD) and not _puede_ver_maternidad(request):
            return Response({"error": "Tu rol no tiene permiso para ver el corral de maternidad."},
                            status=status.HTTP_403_FORBIDDEN)

        limit_raw = request.query_params.get('limit', '25')
        try:
            limit = max(1, min(int(limit_raw), 200))
        except ValueError:
            limit = 25

        fb = FirebaseService()
        try:
            historial = fb.obtener_historial_corral(corral_id=corral_id, limit=limit)
        except Exception as exc:
            return Response(
                {"error": "Error al obtener historial desde Firebase.", "detalle": str(exc)},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )

        return Response(
            {
                "status": "success",
                **historial,
            },
            status=status.HTTP_200_OK,
        )


class SensoresListCreateAPIView(APIView):
    """
    Lista e inscribe sensores en el sistema.
    """
    serializer_class = SensorSerializer

    def get(self, request, *args, **kwargs):
        sensores = Sensor.objects.all().order_by('id')
        return Response(
            {
                "status": "success",
                "total": sensores.count(),
                "sensores": SensorSerializer(sensores, many=True).data,
            },
            status=status.HTTP_200_OK,
        )

    def post(self, request, *args, **kwargs):
        perm = EsAdministradorOVeterinario()
        if not perm.has_permission(request, self):
            return Response({"error": perm.message}, status=status.HTTP_403_FORBIDDEN)

        serializer = SensorSerializer(data=request.data)
        if serializer.is_valid():
            sensor = serializer.save()
            return Response(SensorSerializer(sensor).data, status=status.HTTP_201_CREATED)
        return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)


class AlertasAPIView(APIView):
    """
    Lista las alertas sanitarias registradas y las alertas activas detectadas en Firebase.
    """
    serializer_class = AlertaSerializer

    def get(self, request, *args, **kwargs):
        estado = request.query_params.get('estado_lectura')
        qs = Alerta.objects.select_related('sensor').order_by('-fecha_hora')
        if estado:
            qs = qs.filter(estado_lectura=estado.strip().upper())

        alertas_bd = AlertaSerializer(qs[:100], many=True).data

        fb = FirebaseService()
        ultima_fb = None
        try:
            ultima_fb = fb.obtener_ultima_lectura()
        except Exception:
            pass

        return Response(
            {
                "status": "success",
                "total_bd": len(alertas_bd),
                "alertas": alertas_bd,
                "alertas_en_vivo_firebase": ultima_fb.get("alertas_detectadas", []) if ultima_fb else [],
            },
            status=status.HTTP_200_OK,
        )


class AlertaDetailAPIView(APIView):
    """
    Permite actualizar el `estado_lectura` (`PENDIENTE` -> `LEIDA` o `RESUELTA`) de una alerta.
    """
    serializer_class = AlertaSerializer

    def patch(self, request, alerta_id: int, *args, **kwargs):
        try:
            alerta = Alerta.objects.select_related('sensor').get(id=alerta_id)
        except Alerta.DoesNotExist:
            return Response({"error": "Alerta no encontrada."}, status=status.HTTP_404_NOT_FOUND)

        serializer = AlertaSerializer(alerta, data=request.data, partial=True)
        if serializer.is_valid():
            alerta_actualizada = serializer.save()
            return Response(
                {
                    "status": "success",
                    "alerta": AlertaSerializer(alerta_actualizada).data,
                },
                status=status.HTTP_200_OK,
            )
        return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)


class VerificacionRFIDOrdeñaAPIView(APIView):
    """
    Integra la lectura de collares RFID en las 38 bajadas de la lechería
    y valida el bloqueo de leche por antibióticos.
    """
    serializer_class = VerificacionRFIDInputSerializer

    def post(self, request, *args, **kwargs):
        codigo_rfid = request.data.get('codigo_rfid')
        bajada = request.data.get('bajada')  # 1 al 38

        if not codigo_rfid:
            return Response({"error": "Código RFID de collar requerido."}, status=status.HTTP_400_BAD_REQUEST)

        if bajada is not None:
            try:
                bajada_int = int(bajada)
                if not (1 <= bajada_int <= 38):
                    return Response(
                        {"error": "El número de bajada debe estar entre 1 y 38."},
                        status=status.HTTP_400_BAD_REQUEST,
                    )
            except (TypeError, ValueError):
                return Response({"error": "El número de bajada debe ser un entero."}, status=status.HTTP_400_BAD_REQUEST)

        try:
            collar = CollarRfid.objects.get(codigo=str(codigo_rfid).strip(), activo=True)
            animal = Animal.objects.get(collar_rfid=collar)
        except (CollarRfid.DoesNotExist, Animal.DoesNotExist):
            return Response(
                {"error": "Collar RFID no registrado o inactivo en el hato."},
                status=status.HTTP_404_NOT_FOUND,
            )

        tratamiento_activo = (
            Tratamiento.objects.filter(
                evento_sanitario=animal.evento_sanitario,
                bloqueo_leche=True,
                fecha_fin__isnull=True,
            ).exists()
            if animal.evento_sanitario
            else False
        )

        if tratamiento_activo:
            return Response(
                {
                    "rfid": codigo_rfid,
                    "animal_id": animal.id,
                    "bajada": bajada,
                    "bloquear_ordenia": True,
                    "alerta_visual": "ALERTA CRÍTICA: Leche con Antibiótico – Aislar",
                    "color": "ROJO",
                },
                status=status.HTTP_200_OK,
            )

        return Response(
            {
                "rfid": codigo_rfid,
                "animal_id": animal.id,
                "bajada": bajada,
                "bloquear_ordenia": False,
                "alerta_visual": "Ordeña Habilitada",
                "color": "VERDE",
            },
            status=status.HTTP_200_OK,
        )


class LoginPINAPIView(APIView):
    """
    Endpoint para autenticación de usuarios operacionales y administrativos mediante PIN de 6 dígitos.
    Emite tokens JWT firmados (`access` y `refresh`) y retorna el rol y permisos RBAC.
    Protegido con rate-limiting (`login_pin`) contra ataques de fuerza bruta.
    """
    serializer_class = LoginPINSerializer
    permission_classes = [permissions.AllowAny]
    throttle_classes = [ScopedRateThrottle]
    throttle_scope = 'login_pin'

    def post(self, request, *args, **kwargs):
        serializer = LoginPINSerializer(data=request.data)
        if not serializer.is_valid():
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

        email = serializer.validated_data['email']
        pin = serializer.validated_data['pin']

        try:
            usuario = Usuario.objects.select_related('rol').get(email=email, activo=True)
        except Usuario.DoesNotExist:
            return Response(
                {"error": "Credenciales inválidas o usuario inactivo."},
                status=status.HTTP_401_UNAUTHORIZED,
            )

        # Verificación criptográfica segura en tiempo constante del PIN hasheado
        if not check_password(pin, usuario.password_hash):
            logger.warning("Intento fallido de login por PIN para el usuario: %s", email)
            return Response({"error": "Credenciales inválidas o usuario inactivo."}, status=status.HTTP_401_UNAUTHORIZED)

        rol_nombre = usuario.rol.nombre.upper() if usuario.rol else "OPERADOR"
        tokens = generar_tokens_para_usuario(usuario)

        return Response(
            {
                "status": "success",
                "mensaje": f"Bienvenido, {usuario.nombre}",
                "tokens": tokens,
                "usuario": UsuarioSerializer(usuario).data,
                "permisos": construir_permisos_rol(rol_nombre),
            },
            status=status.HTTP_200_OK,
        )


class FirebaseLoginAPIView(APIView):
    """
    Primer ingreso desde la app: la app inicia sesión con Google mediante Firebase Authentication
    y envía el ID token de Firebase. Django:
      1. verifica la firma y que el token sea del proyecto de Firebase (y del proveedor Google),
      2. comprueba que el correo esté autorizado y activo en la tabla `usuario`
         (el administrador lo gestiona desde la app: Ajustes -> Usuarios),
      3. emite los JWT con el rol y sus permisos (RBAC).
    """
    serializer_class = FirebaseLoginSerializer
    permission_classes = [permissions.AllowAny]
    throttle_classes = [ScopedRateThrottle]
    throttle_scope = 'login_pin'

    def post(self, request, *args, **kwargs):
        serializer = FirebaseLoginSerializer(data=request.data)
        if not serializer.is_valid():
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

        try:
            info = google_id_token.verify_firebase_token(
                serializer.validated_data['id_token'],
                google_requests.Request(),
                audience=settings.FIREBASE_PROJECT_ID,
            )
        except ValueError:
            info = None
        if not info:
            return Response({"error": "Token de Firebase inválido o vencido."}, status=status.HTTP_401_UNAUTHORIZED)

        if (info.get('firebase') or {}).get('sign_in_provider') != 'google.com':
            return Response({"error": "Solo se permite ingresar con Google."}, status=status.HTTP_401_UNAUTHORIZED)

        email = str(info.get('email') or '').strip().lower()
        if not email or not info.get('email_verified'):
            return Response({"error": "La cuenta de Google no tiene un correo verificado."},
                            status=status.HTTP_401_UNAUTHORIZED)

        usuario = Usuario.objects.select_related('rol').filter(email__iexact=email).first()
        if usuario is None or not usuario.activo:
            logger.warning("Ingreso rechazado, correo no autorizado: %s", email)
            return Response(
                {"error": "Tu correo no está autorizado. Pide al administrador que te agregue en Ajustes → Usuarios."},
                status=status.HTTP_403_FORBIDDEN,
            )

        rol_nombre = usuario.rol.nombre.upper() if usuario.rol else "OPERADOR"
        return Response(
            {
                "status": "success",
                "mensaje": f"Bienvenido, {usuario.nombre}",
                "tokens": generar_tokens_para_usuario(usuario),
                "usuario": UsuarioSerializer(usuario).data,
                "permisos": construir_permisos_rol(rol_nombre),
            },
            status=status.HTTP_200_OK,
        )


def _es_admin_activo(usuario) -> bool:
    return usuario.activo and usuario.rol is not None and usuario.rol.nombre.upper() == "ADMINISTRADOR"


class UsuariosAutorizadosAPIView(APIView):
    """
    Gestión de correos autorizados (solo permiso `gestionar_usuarios`).
    GET  -> lista de usuarios con su rol y estado.
    POST -> {"email", "nombre", "rol"}: autoriza un correo (o lo reactiva si ya existía).
    """
    serializer_class = UsuarioAutorizadoInputSerializer
    permission_classes = [TienePermiso('gestionar_usuarios')]

    def get(self, request, *args, **kwargs):
        usuarios = Usuario.objects.select_related('rol').order_by('-activo', 'nombre')
        return Response(UsuarioSerializer(usuarios, many=True).data, status=status.HTTP_200_OK)

    def post(self, request, *args, **kwargs):
        serializer = UsuarioAutorizadoInputSerializer(data=request.data)
        if not serializer.is_valid():
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)
        datos = serializer.validated_data
        if not datos.get('email') or not datos.get('rol'):
            return Response({"error": "Correo y rol son obligatorios."}, status=status.HTTP_400_BAD_REQUEST)

        rol, _ = Rol.objects.get_or_create(nombre=datos['rol'])
        nombre = (datos.get('nombre') or datos['email'].split('@')[0])[:100]
        usuario = Usuario.objects.filter(email__iexact=datos['email']).first()
        if usuario is None:
            usuario = Usuario.objects.create(
                email=datos['email'], nombre=nombre, rol=rol, activo=True,
                password_hash=make_password(None),  # entra con Google; el PIN vive en su teléfono
            )
            codigo = status.HTTP_201_CREATED
        else:
            usuario.nombre, usuario.rol, usuario.activo = nombre, rol, True
            usuario.save(update_fields=['nombre', 'rol', 'activo'])
            codigo = status.HTTP_200_OK
        logger.info("Correo autorizado por %s: %s (%s)", request.user, usuario.email, rol.nombre)
        return Response(UsuarioSerializer(usuario).data, status=codigo)


class UsuarioAutorizadoDetalleAPIView(APIView):
    """
    PATCH {"nombre"?, "rol"?, "activo"?}: cambia el rol o desactiva (no se borra, queda el historial).
    Resguardos: nadie se quita su propio acceso de administrador y siempre queda un administrador activo.
    """
    serializer_class = UsuarioAutorizadoInputSerializer
    permission_classes = [TienePermiso('gestionar_usuarios')]

    def patch(self, request, usuario_id, *args, **kwargs):
        usuario = Usuario.objects.select_related('rol').filter(id=usuario_id).first()
        if usuario is None:
            return Response({"error": "Usuario no encontrado."}, status=status.HTTP_404_NOT_FOUND)
        serializer = UsuarioAutorizadoInputSerializer(data=request.data, partial=True)
        if not serializer.is_valid():
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)
        datos = serializer.validated_data

        nuevo_activo = datos.get('activo', usuario.activo)
        nuevo_rol = datos.get('rol', usuario.rol.nombre.upper() if usuario.rol else "OPERADOR")
        deja_de_ser_admin = _es_admin_activo(usuario) and (not nuevo_activo or nuevo_rol != "ADMINISTRADOR")
        if deja_de_ser_admin:
            if usuario.id == getattr(request.user, 'id', None):
                return Response({"error": "No puedes quitarte tu propio acceso de administrador."},
                                status=status.HTTP_400_BAD_REQUEST)
            otros_admins = Usuario.objects.filter(activo=True, rol__nombre__iexact="ADMINISTRADOR").exclude(id=usuario.id)
            if not otros_admins.exists():
                return Response({"error": "Debe quedar al menos un administrador activo."},
                                status=status.HTTP_400_BAD_REQUEST)

        if 'nombre' in datos and datos['nombre'].strip():
            usuario.nombre = datos['nombre'].strip()[:100]
        if 'rol' in datos:
            usuario.rol, _ = Rol.objects.get_or_create(nombre=datos['rol'])
        usuario.activo = nuevo_activo
        usuario.save(update_fields=['nombre', 'rol', 'activo'])
        logger.info("Usuario %s modificado por %s: rol=%s activo=%s", usuario.email, request.user,
                    usuario.rol.nombre, usuario.activo)
        return Response(UsuarioSerializer(usuario).data, status=status.HTTP_200_OK)


class RegistroUsuarioPINAPIView(APIView):
    """
    Endpoint administrativo para registrar nuevos usuarios asignándoles un PIN de 6 dígitos.
    Requiere rol ADMINISTRADOR (o bootstrapping inicial si la tabla de usuarios está vacía).
    """
    serializer_class = RegistroUsuarioPINSerializer
    permission_classes = [PermisoRegistroUsuario]

    def post(self, request, *args, **kwargs):
        serializer = RegistroUsuarioPINSerializer(data=request.data)
        if serializer.is_valid():
            usuario = serializer.save()
            logger.info("Usuario registrado exitosamente con PIN: %s", usuario.email)
            return Response(
                {
                    "status": "success",
                    "mensaje": "Usuario creado exitosamente con autenticación por PIN.",
                    "usuario": UsuarioSerializer(usuario).data,
                },
                status=status.HTTP_201_CREATED,
            )

        return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)


class RolesListCreateAPIView(APIView):
    """
    Permite consultar o crear roles del organigrama (ADMINISTRADOR, VETERINARIO, PARTERO, TERNERERO, LECHERO).
    """
    serializer_class = RolSerializer
    permission_classes = [PermisoRegistroUsuario]

    def get(self, request, *args, **kwargs):
        roles = Rol.objects.all().order_by('id')
        return Response(RolSerializer(roles, many=True).data, status=status.HTTP_200_OK)

    def post(self, request, *args, **kwargs):
        serializer = RolSerializer(data=request.data)
        if serializer.is_valid():
            rol = serializer.save()
            return Response(RolSerializer(rol).data, status=status.HTTP_201_CREATED)
        return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)


class RefreshTokenPINAPIView(APIView):
    """
    Rota y emite nuevos tokens JWT (`access` y `refresh`) para usuarios operativos (`Usuario`)
    preservando sus claims RBAC y verificando que el usuario siga activo.
    """
    serializer_class = RefreshTokenPINSerializer
    permission_classes = [permissions.AllowAny]

    def post(self, request, *args, **kwargs):
        serializer = RefreshTokenPINSerializer(data=request.data)
        if not serializer.is_valid():
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

        raw_refresh = serializer.validated_data['refresh']
        try:
            refresh_token = RefreshToken(raw_refresh)
        except TokenError:
            return Response(
                {"error": "Token refresh inválido o expirado."},
                status=status.HTTP_401_UNAUTHORIZED,
            )

        usuario_id = refresh_token.get('usuario_id') or refresh_token.get('user_id')
        if not usuario_id:
            return Response(
                {"error": "El token no contiene identificador de usuario válido."},
                status=status.HTTP_401_UNAUTHORIZED,
            )

        try:
            usuario = Usuario.objects.select_related('rol').get(id=usuario_id, activo=True)
        except Usuario.DoesNotExist:
            return Response(
                {"error": "Usuario no encontrado o inactivo."},
                status=status.HTTP_401_UNAUTHORIZED,
            )

        try:
            refresh_token.blacklist()  # el token usado ya no sirve (rotación)
        except Exception as exc:  # no bloquear el refresco por la lista negra
            logger.warning("No se pudo invalidar el refresh usado: %s", exc)
        tokens = generar_tokens_para_usuario(usuario)
        return Response(tokens, status=status.HTTP_200_OK)


class LogoutAPIView(APIView):
    """Cierra la sesión del teléfono: el token de renovación queda invalidado (lista negra)."""
    serializer_class = LogoutSerializer
    permission_classes = [permissions.AllowAny]

    def post(self, request, *args, **kwargs):
        serializer = LogoutSerializer(data=request.data)
        if not serializer.is_valid():
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)
        try:
            RefreshToken(serializer.validated_data['refresh']).blacklist()
        except TokenError:
            pass  # ya vencido o ya invalidado: el resultado es el mismo
        return Response({"status": "success"}, status=status.HTTP_200_OK)


class ConfiguracionCorralesAPIView(APIView):
    """GET: configuración de los corrales (edad de los terneros). Requiere `ver_indices`."""
    serializer_class = ConfiguracionCorralSerializer
    permission_classes = [TienePermiso('ver_indices')]

    def get(self, request, *args, **kwargs):
        return Response(ConfiguracionCorralSerializer(ConfiguracionCorral.objects.all(), many=True).data)


class ConfiguracionCorralDetalleAPIView(APIView):
    """PUT {"edad_dias", "nombre"?}: requiere `editar_umbrales` (administrador o veterinario)."""
    serializer_class = ConfiguracionCorralSerializer
    permission_classes = [TienePermiso('editar_umbrales')]

    def put(self, request, corral_id, *args, **kwargs):
        if not 1 <= corral_id <= 100:
            return Response({"error": "Corral fuera de rango (1-100)."}, status=status.HTTP_400_BAD_REQUEST)
        config, _ = ConfiguracionCorral.objects.get_or_create(corral_id=corral_id)
        serializer = ConfiguracionCorralSerializer(config, data=request.data, partial=True)
        if not serializer.is_valid():
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)
        serializer.save(actualizado_por=getattr(request.user, 'email', '') or str(request.user))
        logger.info("Corral %s configurado por %s: %s", corral_id, request.user, serializer.data)
        return Response(serializer.data, status=status.HTTP_200_OK)


# ----------------------------------------------------------------------------
# Reportes ambientales (solo administrador: permiso `ver_reportes`)
# ----------------------------------------------------------------------------
def _parametros_reporte(request):
    """Corral pedido (o todos los permitidos) y si se incluye el histórico de demostración."""
    from . import reportes

    incluir_demo = request.query_params.get('demo', '1') != '0'
    permitidos = reportes.corrales_con_datos(incluir_demo)
    permisos = getattr(request.user, 'permisos', {})
    if not getattr(request.user, 'is_superuser', False) and not permisos.get('ver_maternidad'):
        maternidad = set(getattr(settings, 'CORRALES_MATERNIDAD', []))
        permitidos = [c for c in permitidos if c not in maternidad]
    corral = request.query_params.get('corral', 'todos')
    if corral in ('', 'todos'):
        return permitidos, permitidos, incluir_demo, None
    try:
        corral_id = int(corral)
    except ValueError:
        return None, permitidos, incluir_demo, "corral debe ser un número o 'todos'."
    if corral_id not in permitidos:
        return [], permitidos, incluir_demo, None
    return [corral_id], permitidos, incluir_demo, None


class ReportesDisponiblesAPIView(APIView):
    """
    GET /api/reportes/ambientales/disponibles/?corral=<id|todos>&demo=<1|0>
    Qué períodos (día, semana, mes, año) tienen datos suficientes para un reporte.
    """
    permission_classes = [TienePermiso('ver_reportes')]

    @extend_schema(responses=OpenApiTypes.OBJECT)
    def get(self, request, *args, **kwargs):
        from . import reportes
        from .models import ResumenAmbientalHora

        aviso = reportes.consolidar_si_corresponde()
        corrales, permitidos, incluir_demo, error = _parametros_reporte(request)
        if error:
            return Response({"error": error}, status=status.HTTP_400_BAD_REQUEST)
        datos = reportes.disponibilidad(corrales, incluir_demo)
        return Response({
            "status": "success",
            "corrales_con_datos": permitidos,
            "hay_demo": ResumenAmbientalHora.objects.filter(origen='demo').exists(),
            "aviso": aviso,
            **datos,
        }, status=status.HTTP_200_OK)


class ReporteAmbientalAPIView(APIView):
    """
    GET /api/reportes/ambientales/?periodo=<dia|semana|mes|anio>&corral=<id|todos>&demo=<1|0>&formato=<json|csv>
    Mínimo, promedio y máximo por variable, serie temporal, tiempo en cada nivel de salud y hallazgos.
    Responde 409 si los datos no cubren el período pedido.
    """
    permission_classes = [TienePermiso('ver_reportes')]

    @extend_schema(responses=OpenApiTypes.OBJECT)
    def get(self, request, *args, **kwargs):
        from django.http import HttpResponse
        from . import reportes

        periodo = request.query_params.get('periodo', '')
        if periodo not in reportes.PERIODOS:
            return Response({"error": f"periodo debe ser uno de: {', '.join(reportes.PERIODOS)}."},
                            status=status.HTTP_400_BAD_REQUEST)
        aviso = reportes.consolidar_si_corresponde()
        corrales, _permitidos, incluir_demo, error = _parametros_reporte(request)
        if error:
            return Response({"error": error}, status=status.HTTP_400_BAD_REQUEST)

        disp = reportes.disponibilidad(corrales, incluir_demo)
        estado_periodo = next(p for p in disp["periodos"] if p["id"] == periodo)
        if not estado_periodo["disponible"]:
            return Response({"error": "No hay datos que cubran este período.", "motivo": estado_periodo["motivo"]},
                            status=status.HTTP_409_CONFLICT)

        edad = 14
        if corrales and len(corrales) == 1:
            config = ConfiguracionCorral.objects.filter(corral_id=corrales[0]).first()
            edad = config.edad_dias if config else edad
        reporte = reportes.generar_reporte(periodo, corrales, incluir_demo, edad_dias=edad)
        reporte["aviso"] = aviso

        if request.query_params.get('formato') == 'csv':
            nombre = f"reporte_{periodo}_{'corral' + str(corrales[0]) if len(corrales or []) == 1 else 'todos'}.csv"
            resp = HttpResponse(reportes.reporte_a_csv(reporte), content_type='text/csv; charset=utf-8')
            resp['Content-Disposition'] = f'attachment; filename="{nombre}"'
            return resp
        return Response({"status": "success", **reporte}, status=status.HTTP_200_OK)
