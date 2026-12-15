import 'package:flutter/foundation.dart' show kReleaseMode;

/// Configuración que cambia entre emulador, celular real y servidor.
///
/// Se puede sobrescribir al compilar, sin tocar el código:
///   flutter run \
///     --dart-define=API_BASE_URL=http://192.168.1.50:8000 \
///     --dart-define=GOOGLE_SERVER_CLIENT_ID=xxxxxxxx.apps.googleusercontent.com
class AppConfig {
  AppConfig._();

  /// Dirección de Django. 10.0.2.2 es el PC visto desde el emulador de Android.
  /// En un celular real usa la IP del PC en la red (por ejemplo http://192.168.1.50:8000).
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL',
      defaultValue: 'http://10.0.2.2:8000');

  /// Opcional. Con google-services.json de Firebase no hace falta: el plugin de Google usa
  /// el "default_web_client_id" que Firebase genera. Úsalo solo si el ingreso falla por client ID.
  static const googleServerClientId =
      String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

  /// Corrales simulados (sin sensor) para la demostración. En la versión release se ocultan:
  /// solo se muestran corrales con nodos reales. Se puede forzar con --dart-define=MOSTRAR_SIMULADOS=true.
  static const mostrarSimulados = bool.fromEnvironment('MOSTRAR_SIMULADOS', defaultValue: !kReleaseMode);

  /// Corrales de maternidad (galpón de partos): solo visibles con el permiso ver_maternidad.
  /// Debe coincidir con CORRALES_MATERNIDAD de Django, que filtra los datos en el servidor.
  static const corralesMaternidad = {3};

  /// Intentos de PIN antes de borrar el acceso guardado y pedir Google otra vez.
  static const maxIntentosPin = 5;

  /// Días que se puede entrar solo con PIN antes de exigir de nuevo Google (con internet).
  /// Se cuentan desde la última vez que Django confirmó la cuenta (cada renovación del
  /// token con internet reinicia el plazo), así que con uso normal no vence nunca.
  /// Debe ser igual o menor que JWT_REFRESH_DIAS de Django.
  static const maxDiasSinGoogle = 180;
}
