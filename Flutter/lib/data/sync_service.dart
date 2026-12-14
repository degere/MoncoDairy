import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/auth_service.dart';
import '../core/config.dart';
import 'alert_service.dart';
import 'local_db.dart';
import 'repository.dart';

enum Conexion { desconocida, enLinea, sinConexion }

class EstadoSync {
  final Conexion conexion;
  final bool sincronizando;
  final DateTime? ultimaSync;
  final String? error;

  const EstadoSync(
      {this.conexion = Conexion.desconocida,
      this.sincronizando = false,
      this.ultimaSync,
      this.error});

  EstadoSync copiar(
          {Conexion? conexion,
          bool? sincronizando,
          DateTime? ultimaSync,
          String? error,
          bool limpiarError = false}) =>
      EstadoSync(
        conexion: conexion ?? this.conexion,
        sincronizando: sincronizando ?? this.sincronizando,
        ultimaSync: ultimaSync ?? this.ultimaSync,
        error: limpiarError ? null : (error ?? this.error),
      );
}

/// Sincronización de bajada (pull) cada 30 s: Django -> SQLite local.
/// La interfaz nunca espera a la red; lee de [LocalDb] y se refresca cuando
/// [datosVersion] cambia.
class SyncService {
  SyncService._();
  static final SyncService instance = SyncService._();

  static const intervalo = Duration(seconds: 30);
  static const _kCursor = 'cursor_recibido_ms';
  static const _kUltimaSync = 'ultima_sync_ms';

  final estado = ValueNotifier<EstadoSync>(const EstadoSync());

  /// Sube cada vez que llegan lecturas nuevas a la base local.
  final datosVersion = ValueNotifier<int>(0);

  Timer? _timer;
  bool _ocupado = false;

  Future<void> iniciar() async {
    if (_timer != null) return;
    final ultima =
        int.tryParse(await LocalDb.instance.leerMeta(_kUltimaSync) ?? '');
    if (ultima != null) {
      estado.value = estado.value
          .copiar(ultimaSync: DateTime.fromMillisecondsSinceEpoch(ultima));
    }
    // Al abrir la app se renueva el token: así llegan el rol y los permisos vigentes.
    unawaited(
        AuthService.instance.refrescarTokens().whenComplete(sincronizarAhora));
    _timer = Timer.periodic(intervalo, (_) => sincronizarAhora());
  }

  void detener() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> sincronizarAhora() async {
    if (_ocupado) return;
    // RBAC: sin permiso ver_indices el servidor no entrega lecturas; no se intenta.
    final sesion = await AuthService.instance.sesionGuardada();
    if (sesion == null || !sesion.puede('ver_indices')) return;
    _ocupado = true;
    estado.value = estado.value.copiar(sincronizando: true);
    var servidorAlcanzable = false;
    try {
      final cursor =
          int.tryParse(await LocalDb.instance.leerMeta(_kCursor) ?? '') ?? 0;
      var resp = await _get('/api/telemetria/sync/?desde_ms=$cursor');
      if (resp.statusCode == 401 &&
          await AuthService.instance.refrescarTokens()) {
        resp = await _get('/api/telemetria/sync/?desde_ms=$cursor');
      }

      if (resp.statusCode == 200) {
        final cuerpo =
            jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
        final lecturas = [
          for (final j in (cuerpo['lecturas'] as List? ?? const []))
            if (j is Map<String, dynamic>) LecturaLocal.desdeApi(j),
        ].whereType<LecturaLocal>().toList();
        await LocalDb.instance.guardarLecturas(lecturas);
        final nuevoCursor = (cuerpo['cursor'] as num?)?.toInt() ?? cursor;
        await LocalDb.instance.escribirMeta(_kCursor, '$nuevoCursor');
        final ahora = DateTime.now();
        await LocalDb.instance
            .escribirMeta(_kUltimaSync, '${ahora.millisecondsSinceEpoch}');
        await LocalDb.instance.purgarAntiguas();
        if (lecturas.isNotEmpty) datosVersion.value++;
        servidorAlcanzable = true;
        await _sincronizarConfiguracionCorrales();
        estado.value = estado.value.copiar(
            conexion: Conexion.enLinea, ultimaSync: ahora, limpiarError: true);
      } else if (resp.statusCode == 403) {
        estado.value = estado.value.copiar(
            conexion: Conexion.enLinea,
            error: 'Tu rol ya no tiene acceso a las lecturas de los corrales.');
        await AuthService.instance
            .refrescarTokens(); // trae los permisos nuevos
      } else if (resp.statusCode == 401) {
        estado.value = estado.value.copiar(
            conexion: Conexion.enLinea,
            error:
                'Tu sesión en el servidor venció. Vuelve a ingresar con Google para recibir datos nuevos.');
      } else {
        estado.value = estado.value.copiar(
            conexion: Conexion.enLinea,
            error: 'El servidor respondió ${resp.statusCode}.');
      }
    } on TimeoutException {
      estado.value = estado.value
          .copiar(conexion: Conexion.sinConexion, limpiarError: true);
    } on SocketException {
      estado.value = estado.value
          .copiar(conexion: Conexion.sinConexion, limpiarError: true);
    } on http.ClientException {
      estado.value = estado.value
          .copiar(conexion: Conexion.sinConexion, limpiarError: true);
    } catch (e) {
      estado.value = estado.value.copiar(error: 'Error al sincronizar: $e');
    } finally {
      // Las alertas se evalúan con lo guardado en el teléfono, haya red o no.
      try {
        await AlertService.instance
            .evaluar(servidorAlcanzable: servidorAlcanzable);
      } catch (e) {
        debugPrint('No se pudieron evaluar las alertas: $e');
      }
      _ocupado = false;
      estado.value = estado.value.copiar(sincronizando: false);
    }
  }

  /// Edad de los terneros por corral (la edita el administrador o el veterinario en Ajustes).
  Future<void> _sincronizarConfiguracionCorrales() async {
    try {
      final resp = await _get('/api/corrales/configuracion/');
      if (resp.statusCode != 200) return;
      final nueva = utf8.decode(resp.bodyBytes);
      if (nueva != await LocalDb.instance.leerMeta('config_corrales')) {
        await LocalRepository.guardarConfiguracion(nueva);
        datosVersion.value++;
      }
    } catch (_) {
      // sin cambios: se usa la configuración guardada
    }
  }

  Future<http.Response> _get(String ruta) async {
    final token = await AuthService.instance.accessToken();
    return http.get(
      Uri.parse('${AppConfig.apiBaseUrl}$ruta'),
      headers: {
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token'
      },
    ).timeout(const Duration(seconds: 10));
  }
}
