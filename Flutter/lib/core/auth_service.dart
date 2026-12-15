import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import '../data/alert_service.dart';
import '../data/local_db.dart';
import '../data/sync_service.dart';
import '../data/tarea_segundo_plano.dart';
import 'config.dart';

/// En qué punto del ingreso está este teléfono.
enum EstadoAuth {
  /// Nunca inició sesión (o se borró el acceso): hay que entrar con Google, con internet.
  sinCuenta,

  /// Entró con Google pero todavía no creó su PIN.
  sinPin,

  /// Ya tiene PIN: entra solo con el PIN, también sin internet.
  conPin,
}

class SesionUsuario {
  final String email;
  final String nombre;
  final String rol;
  final String accessToken;
  final String refreshToken;

  /// Última vez que Google/Django confirmaron esta cuenta.
  final DateTime verificadoEn;

  const SesionUsuario({
    required this.email,
    required this.nombre,
    required this.rol,
    required this.accessToken,
    required this.refreshToken,
    required this.verificadoEn,
  });

  Map<String, dynamic> toJson() => {
        'email': email,
        'nombre': nombre,
        'rol': rol,
        'access': accessToken,
        'refresh': refreshToken,
        'verificadoEn': verificadoEn.toIso8601String(),
      };

  static SesionUsuario? fromJson(Map<String, dynamic> j) {
    final verificado = DateTime.tryParse('${j['verificadoEn']}');
    if (j['email'] is! String || verificado == null) return null;
    return SesionUsuario(
      email: j['email'] as String,
      nombre: (j['nombre'] as String?) ?? '',
      rol: (j['rol'] as String?) ?? 'OPERADOR',
      accessToken: (j['access'] as String?) ?? '',
      refreshToken: (j['refresh'] as String?) ?? '',
      verificadoEn: verificado,
    );
  }

  /// Permisos RBAC que Django firmó dentro del token (claim "permisos").
  /// La app no tiene su propia lista de roles: solo obedece lo que dice el token.
  Map<String, dynamic> get permisos {
    final claim = claimsJwt(accessToken)['permisos'];
    return claim is Map ? claim.cast<String, dynamic>() : const {};
  }

  bool puede(String permiso) => permisos[permiso] == true;

  /// Rol legible para la interfaz ("Veterinario").
  String get rolLegible {
    final r = (permisos['rol'] as String?) ?? rol;
    return r.isEmpty ? '' : r[0] + r.substring(1).toLowerCase();
  }
}

/// Lee (sin verificar la firma) el contenido de un JWT. La firma la verifica Django;
/// aquí solo se usa para decidir qué mostrar en pantalla.
Map<String, dynamic> claimsJwt(String token) {
  try {
    final partes = token.split('.');
    if (partes.length != 3) return const {};
    final json = utf8.decode(base64Url.decode(base64Url.normalize(partes[1])));
    return jsonDecode(json) as Map<String, dynamic>;
  } catch (_) {
    return const {};
  }
}

class AuthException implements Exception {
  final String mensaje;
  const AuthException(this.mensaje);

  @override
  String toString() => mensaje;
}

enum EstadoPin { correcto, incorrecto, bloqueado, expirado }

class ResultadoPin {
  final EstadoPin estado;
  final int intentosRestantes;
  const ResultadoPin(this.estado, [this.intentosRestantes = 0]);
}

/// Ingreso Offline-First:
///  1. Primera vez: Google + internet. Django confirma que el correo está autorizado.
///  2. Se crea un PIN de 6 dígitos que vive solo en este teléfono (hash + sal, almacenamiento seguro).
///  3. Las siguientes veces se entra con el PIN, sin internet.
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  static const _kSesion = 'sesion';
  static const _kPinHash = 'pin_hash';
  static const _kPinSal = 'pin_sal';
  static const _kFallos = 'pin_fallos';

  static const _iteraciones = 20000;

  final _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  /// Sesión actual para la interfaz (se actualiza al entrar, al renovar tokens y al salir).
  final sesion = ValueNotifier<SesionUsuario?>(null);

  /// Atajo para la interfaz: ¿el usuario actual tiene este permiso?
  bool puede(String permiso) => sesion.value?.puede(permiso) ?? false;

  // ------------------------------------------------------------ estado
  /// Última sesión leída del almacenamiento, para no avisar cambios que no existen.
  String? _sesionLeida;

  Future<SesionUsuario?> sesionGuardada() async {
    final raw = await _storage.read(key: _kSesion);
    if (raw == null) return null;
    // Si nada cambió se devuelve el mismo objeto SIN notificar. Antes cada lectura creaba
    // una sesión nueva y avisaba a la interfaz: la pantalla se reconstruía, volvía a leer la
    // sesión y así sin fin (la lista de corrales quedaba cargando para siempre).
    if (raw == _sesionLeida && sesion.value != null) return sesion.value;
    try {
      final s = SesionUsuario.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      _sesionLeida = raw;
      sesion.value = s;
      return s;
    } catch (_) {
      return null;
    }
  }

  Future<void> _guardarSesion(SesionUsuario s) async {
    final raw = jsonEncode(s.toJson());
    await _storage.write(key: _kSesion, value: raw);
    _sesionLeida = raw;
    sesion.value = s;
  }

  Future<EstadoAuth> estado() async {
    final sesion = await sesionGuardada();
    if (sesion == null) {
      await _borrarTodo();
      return EstadoAuth.sinCuenta;
    }
    final hash = await _storage.read(key: _kPinHash);
    return hash == null ? EstadoAuth.sinPin : EstadoAuth.conPin;
  }

  // ------------------------------------------------------- Google (online)
  /// Inicializa Firebase con android/app/google-services.json (solo se usa para autenticar).
  Future<void> _asegurarFirebase() async {
    if (Firebase.apps.isNotEmpty) return;
    try {
      await Firebase.initializeApp();
    } catch (_) {
      throw const AuthException(
          'Firebase no está configurado: falta android/app/google-services.json (ver README, paso Firebase).');
    }
  }

  /// Primer ingreso: Google -> Firebase Authentication -> Django.
  /// Django verifica el token de Firebase y que el correo esté autorizado en Firebase.
  Future<SesionUsuario> iniciarConGoogle() async {
    await _asegurarFirebase();
    final google = GoogleSignIn(
      scopes: const ['email'],
      // Normalmente no hace falta: el plugin toma default_web_client_id de google-services.json.
      serverClientId: AppConfig.googleServerClientId.isEmpty
          ? null
          : AppConfig.googleServerClientId,
    );

    String? firebaseToken;
    try {
      await google
          .signOut()
          .catchError((_) => null); // así siempre deja elegir la cuenta
      final cuenta = await google.signIn();
      if (cuenta == null) throw const AuthException('Ingreso cancelado.');
      final googleAuth = await cuenta.authentication;
      final credencial = GoogleAuthProvider.credential(
        idToken: googleAuth.idToken,
        accessToken: googleAuth.accessToken,
      );
      final resultado =
          await FirebaseAuth.instance.signInWithCredential(credencial);
      firebaseToken = await resultado.user?.getIdToken();
    } on PlatformException catch (e) {
      if (e.code == GoogleSignIn.kNetworkError)
        throw const AuthException(_sinInternet);
      throw AuthException('No se pudo iniciar sesión con Google (${e.code}). '
          'Revisa que el SHA-1 esté registrado en Firebase.');
    } on FirebaseAuthException catch (e) {
      if (e.code == 'network-request-failed')
        throw const AuthException(_sinInternet);
      throw AuthException('Firebase rechazó el ingreso (${e.code}).');
    }
    if (firebaseToken == null)
      throw const AuthException('Firebase no entregó el token de identidad.');

    final http.Response resp;
    try {
      resp = await http
          .post(
            Uri.parse('${AppConfig.apiBaseUrl}/api/auth/firebase/'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'id_token': firebaseToken}),
          )
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const AuthException(_sinInternet);
    } on SocketException {
      throw const AuthException(_sinInternet);
    } on http.ClientException {
      throw const AuthException(_sinInternet);
    }

    Map<String, dynamic> cuerpo = {};
    try {
      cuerpo = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {}

    if (resp.statusCode != 200) {
      throw AuthException((cuerpo['error'] as String?) ??
          'El servidor rechazó el ingreso (${resp.statusCode}).');
    }

    final tokens = (cuerpo['tokens'] as Map?) ?? const {};
    final usuario = (cuerpo['usuario'] as Map?) ?? const {};
    final permisos = (cuerpo['permisos'] as Map?) ?? const {};
    final sesion = SesionUsuario(
      email: (usuario['email'] as String?) ?? '',
      nombre: (usuario['nombre'] as String?) ?? '',
      rol: (permisos['rol'] as String?) ?? 'OPERADOR',
      accessToken: (tokens['access'] as String?) ?? '',
      refreshToken: (tokens['refresh'] as String?) ?? '',
      verificadoEn: DateTime.now(),
    );
    if (sesion.email.isEmpty || sesion.accessToken.isEmpty) {
      throw const AuthException('Respuesta inesperada del servidor.');
    }

    // Una cuenta nueva siempre crea su propio PIN.
    await _storage.delete(key: _kPinHash);
    await _storage.delete(key: _kPinSal);
    await _storage.delete(key: _kFallos);
    await _guardarSesion(sesion);
    return sesion;
  }

  static const _sinInternet =
      'Necesitas internet y que el servidor esté disponible para el primer ingreso con Google.';

  // ------------------------------------------------ tokens para la sincronización
  Future<String?> accessToken() async => (await sesionGuardada())?.accessToken;

  /// Renueva los tokens JWT con Django. Si funciona, Django confirmó que la cuenta
  /// sigue activa, así que también se renueva el plazo para entrar solo con PIN.
  ///
  /// Una sola renovación a la vez: Django invalida el token usado (rotación), así que dos
  /// renovaciones simultáneas (sincronización + Ajustes, por ejemplo) hacían que la segunda
  /// fallara con 401. Las llamadas que llegan mientras hay una en curso esperan su resultado.
  Future<bool> refrescarTokens() =>
      _renovacionEnCurso ??= _renovarTokens().whenComplete(() => _renovacionEnCurso = null);

  Future<bool>? _renovacionEnCurso;

  Future<bool> _renovarTokens() async {
    final sesion = await sesionGuardada();
    if (sesion == null || sesion.refreshToken.isEmpty) return false;
    try {
      final resp = await http
          .post(
            Uri.parse('${AppConfig.apiBaseUrl}/api/auth/token/refresh/'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'refresh': sesion.refreshToken}),
          )
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return false;
      final cuerpo =
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      final access = cuerpo['access'] as String?;
      if (access == null || access.isEmpty) return false;
      final nueva = SesionUsuario(
        email: sesion.email,
        nombre: sesion.nombre,
        // El rol puede haber cambiado: el token nuevo trae el rol vigente en Django.
        rol: (claimsJwt(access)['rol'] as String?) ?? sesion.rol,
        accessToken: access,
        refreshToken: (cuerpo['refresh'] as String?) ?? sesion.refreshToken,
        verificadoEn: DateTime.now(),
      );
      await _guardarSesion(nueva);
      return true;
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------------------------ PIN (local)
  Future<void> crearPin(String pin) async {
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      throw const AuthException('El PIN debe tener 6 números.');
    }
    final sal = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    final hash = await _derivar(pin, sal);
    await _storage.write(key: _kPinSal, value: base64Encode(sal));
    await _storage.write(key: _kPinHash, value: base64Encode(hash));
    await _storage.write(key: _kFallos, value: '0');
  }

  Future<ResultadoPin> validarPin(String pin) async {
    final sesion = await sesionGuardada();
    final hashGuardado = await _storage.read(key: _kPinHash);
    final salGuardada = await _storage.read(key: _kPinSal);
    if (sesion == null || hashGuardado == null || salGuardada == null) {
      return const ResultadoPin(EstadoPin.expirado);
    }
    if (DateTime.now().difference(sesion.verificadoEn).inDays >=
        AppConfig.maxDiasSinGoogle) {
      return const ResultadoPin(EstadoPin.expirado);
    }

    final fallos = int.tryParse(await _storage.read(key: _kFallos) ?? '0') ?? 0;
    if (fallos >= AppConfig.maxIntentosPin) {
      await cerrarCuenta();
      return const ResultadoPin(EstadoPin.bloqueado);
    }

    final calculado = await _derivar(pin, base64Decode(salGuardada));
    if (_iguales(calculado, base64Decode(hashGuardado))) {
      await _storage.write(key: _kFallos, value: '0');
      return const ResultadoPin(EstadoPin.correcto);
    }

    final nuevos = fallos + 1;
    if (nuevos >= AppConfig.maxIntentosPin) {
      await cerrarCuenta();
      return const ResultadoPin(EstadoPin.bloqueado);
    }
    await _storage.write(key: _kFallos, value: '$nuevos');
    return ResultadoPin(
        EstadoPin.incorrecto, AppConfig.maxIntentosPin - nuevos);
  }

  /// "Olvidé mi PIN" / "Usar otra cuenta": borra todo lo guardado en este teléfono.
  Future<void> cerrarCuenta() async {
    // Invalida en el servidor el token de renovación (si hay red); si no, vence solo en 7 días.
    final anterior = await sesionGuardada();
    if (anterior != null && anterior.refreshToken.isNotEmpty) {
      try {
        await http
            .post(
              Uri.parse('${AppConfig.apiBaseUrl}/api/auth/logout/'),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({'refresh': anterior.refreshToken}),
            )
            .timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    await _borrarTodo();
    _sesionLeida = null;
    sesion.value = null;
    SyncService.instance.detener();
    await cancelarTareaSegundoPlano();
    // Otro usuario (quizás con otro rol) podría usar este teléfono: no dejar datos del anterior.
    try {
      await LocalDb.instance.borrarTodo();
      AlertService.instance.activas.value = const [];
    } catch (_) {}
    try {
      await GoogleSignIn().signOut();
      if (Firebase.apps.isNotEmpty) await FirebaseAuth.instance.signOut();
    } catch (_) {}
  }

  // ---------------------------------------------------------------- interno
  Future<void> _borrarTodo() async {
    for (final k in [_kSesion, _kPinHash, _kPinSal, _kFallos]) {
      await _storage.delete(key: k);
    }
  }

  Future<List<int>> _derivar(String pin, List<int> sal) async {
    final pbkdf2 = Pbkdf2(
        macAlgorithm: Hmac.sha256(), iterations: _iteraciones, bits: 256);
    final clave = await pbkdf2.deriveKeyFromPassword(password: pin, nonce: sal);
    return clave.extractBytes();
  }

  bool _iguales(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
