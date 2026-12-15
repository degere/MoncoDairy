/// Reglas del ingreso (Google la primera vez, PIN local después).
///
/// Opcional al compilar:
///   --dart-define=GOOGLE_SERVER_CLIENT_ID=xxxxxxxx.apps.googleusercontent.com
/// Con el google-services.json de Firebase normalmente no hace falta.
class AppConfig {
  AppConfig._();

  static const googleServerClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

  /// Intentos de PIN antes de borrar el acceso guardado y pedir Google otra vez.
  static const maxIntentosPin = 5;

  /// Días que se puede entrar solo con PIN antes de exigir de nuevo Google (con internet).
  /// Se cuentan desde la última vez que Django confirmó la cuenta (cada renovación del
  /// token con internet reinicia el plazo). Debe ser igual o menor que JWT_REFRESH_DIAS de Django.
  static const maxDiasSinGoogle = 180;
}