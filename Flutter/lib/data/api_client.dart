import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:http/http.dart' as http;

import '../core/auth_service.dart';
import '../core/config.dart';

class ApiException implements Exception {
  final String mensaje;
  final int? codigo;
  const ApiException(this.mensaje, [this.codigo]);

  @override
  String toString() => mensaje;
}

/// Llamadas a Django con el token del usuario. Si el token venció, lo renueva una vez.
/// Para acciones que requieren conexión (por ejemplo, gestionar usuarios).
class ApiClient {
  ApiClient._();
  static final ApiClient instance = ApiClient._();

  Future<dynamic> get(String ruta) => _enviar('GET', ruta);
  Future<dynamic> post(String ruta, Map<String, dynamic> cuerpo) =>
      _enviar('POST', ruta, cuerpo);
  Future<dynamic> patch(String ruta, Map<String, dynamic> cuerpo) =>
      _enviar('PATCH', ruta, cuerpo);
  Future<dynamic> put(String ruta, Map<String, dynamic> cuerpo) =>
      _enviar('PUT', ruta, cuerpo);

  /// GET que devuelve el cuerpo como texto (por ejemplo, un CSV).
  Future<String> getTexto(String ruta) async {
    var resp = await _una('GET', ruta, null);
    if (resp.statusCode == 401 &&
        await AuthService.instance.refrescarTokens()) {
      resp = await _una('GET', ruta, null);
    }
    final texto = utf8.decode(resp.bodyBytes);
    if (resp.statusCode >= 200 && resp.statusCode < 300) return texto;
    dynamic datos;
    try {
      datos = jsonDecode(texto);
    } catch (_) {}
    throw ApiException(_mensajeError(resp.statusCode, datos), resp.statusCode);
  }

  Future<dynamic> _enviar(String metodo, String ruta,
      [Map<String, dynamic>? cuerpo]) async {
    var resp = await _una(metodo, ruta, cuerpo);
    if (resp.statusCode == 401 &&
        await AuthService.instance.refrescarTokens()) {
      resp = await _una(metodo, ruta, cuerpo);
    }
    dynamic datos;
    try {
      datos = resp.bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(resp.bodyBytes));
    } catch (_) {}
    if (resp.statusCode >= 200 && resp.statusCode < 300) return datos;
    throw ApiException(_mensajeError(resp.statusCode, datos), resp.statusCode);
  }

  Future<http.Response> _una(
      String metodo, String ruta, Map<String, dynamic>? cuerpo) async {
    final token = await AuthService.instance.accessToken();
    final req = http.Request(metodo, Uri.parse('${AppConfig.apiBaseUrl}$ruta'))
      ..headers['Content-Type'] = 'application/json'
      ..headers['Authorization'] = 'Bearer ${token ?? ''}';
    if (cuerpo != null) req.body = jsonEncode(cuerpo);
    try {
      return await http.Response.fromStream(
          await req.send().timeout(const Duration(seconds: 12)));
    } on TimeoutException {
      throw const ApiException('Sin conexión con el servidor.');
    } on SocketException {
      throw const ApiException('Sin conexión con el servidor.');
    } on http.ClientException {
      throw const ApiException('Sin conexión con el servidor.');
    }
  }

  static String _mensajeError(int codigo, dynamic datos) {
    if (datos is Map) {
      if (datos['error'] is String) return datos['error'] as String;
      if (datos['detail'] is String) return datos['detail'] as String;
      final primero =
          datos.values.whereType<List>().expand((l) => l).firstOrNull;
      if (primero != null) return '$primero';
    }
    return switch (codigo) {
      401 => 'Tu sesión venció. Vuelve a ingresar con Google.',
      403 => 'Tu rol no tiene permiso para esta acción.',
      _ => 'El servidor respondió $codigo.',
    };
  }
}
