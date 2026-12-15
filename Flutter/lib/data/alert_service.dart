import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../core/auth_service.dart';
import '../core/indices.dart';
import '../models/models.dart';
import 'local_db.dart';
import 'repository.dart';

/// Una alerta de salud de un corral (un índice fuera de rango, o el nodo sin reportar).
class AlertaSalud {
  final String id; // "c1_ith", "c1_sin_datos"
  final int corralId;
  final String indiceId;
  final NivelIndice nivel;
  final String titulo;
  final String mensaje;
  final String recomendacion;
  final DateTime inicio;
  final DateTime actualizada;
  final bool activa;
  final DateTime? resuelta;

  const AlertaSalud({
    required this.id,
    required this.corralId,
    required this.indiceId,
    required this.nivel,
    required this.titulo,
    required this.mensaje,
    this.recomendacion = '',
    required this.inicio,
    required this.actualizada,
    this.activa = true,
    this.resuelta,
  });

  Map<String, Object?> aFila() => {
        'id': id,
        'corral_id': corralId,
        'indice_id': indiceId,
        'nivel': nivel.index,
        'titulo': titulo,
        'mensaje': mensaje,
        'recomendacion': recomendacion,
        'inicio_ms': inicio.millisecondsSinceEpoch,
        'actualizada_ms': actualizada.millisecondsSinceEpoch,
        'activa': activa ? 1 : 0,
        'resuelta_ms': resuelta?.millisecondsSinceEpoch,
      };

  static AlertaSalud desdeFila(Map<String, Object?> f) => AlertaSalud(
        id: f['id'] as String,
        corralId: f['corral_id'] as int,
        indiceId: f['indice_id'] as String,
        nivel: NivelIndice.values[f['nivel'] as int],
        titulo: f['titulo'] as String,
        mensaje: f['mensaje'] as String,
        recomendacion: f['recomendacion'] as String,
        inicio: DateTime.fromMillisecondsSinceEpoch(f['inicio_ms'] as int),
        actualizada:
            DateTime.fromMillisecondsSinceEpoch(f['actualizada_ms'] as int),
        activa: f['activa'] == 1,
        resuelta: f['resuelta_ms'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(f['resuelta_ms'] as int),
      );

  /// Id numérico estable (FNV-1a) para la notificación: el mismo en primer y segundo plano.
  int get idNotificacion {
    var h = 0x811c9dc5;
    for (final c in id.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0x7fffffff;
    }
    return h;
  }
}

/// Evalúa los índices de los corrales con sensor y:
///  - guarda las alertas activas en la base local (se ven siempre en la app),
///  - muestra una notificación del teléfono cuando una alerta aparece o empeora
///    a nivel Riesgo/Peligro, o cuando el nodo deja de reportar,
///  - quita la notificación cuando la condición se normaliza.
/// Funciona igual en primer plano y en la tarea de segundo plano (Workmanager).
class AlertService {
  AlertService._();
  static final AlertService instance = AlertService._();

  static const canalId = 'alertas_salud';
  static const canalNombre = 'Alertas de salud de terneros';
  static const sinDatosTras = Duration(minutes: 10);

  final _notificaciones = FlutterLocalNotificationsPlugin();
  bool _iniciado = false;

  /// Alertas activas, para la interfaz (banner y pantalla de Avisos).
  final activas = ValueNotifier<List<AlertaSalud>>(const []);

  Future<void> iniciar() async {
    if (_iniciado) return;
    await _notificaciones.initialize(
      const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher')),
    );
    _iniciado = true;
    activas.value = await LocalDb.instance.alertasActivas();
  }

  /// Android 13+: pide permiso de notificaciones (solo en primer plano).
  Future<void> pedirPermiso() async {
    await iniciar();
    await _notificaciones
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  }

  /// [servidorAlcanzable]: la última sincronización funcionó, así que una lectura
  /// antigua significa que el nodo dejó de enviar (y no que el teléfono está sin red).
  Future<void> evaluar({bool servidorAlcanzable = false}) async {
    await iniciar();
    final ahora = DateTime.now();
    // RBAC: también corre en segundo plano, así que lee la sesión guardada (no la de la interfaz).
    final sesion = await AuthService.instance.sesionGuardada();
    final veIndices = sesion?.puede('ver_indices') ?? false;
    final recibeAlertas = sesion?.puede('recibir_alertas') ?? false;
    final veMaternidad = sesion?.puede('ver_maternidad') ?? false;
    final corrales =
        veIndices ? await LocalRepository().getCorrales() : const <Corral>[];

    final actuales = <String, AlertaSalud>{};
    for (final c in corrales
        .where((c) => c.enVivo && (veMaternidad || !c.esMaternidad))) {
      for (final i in c.indices.where((i) => i.nivel != NivelIndice.optimo)) {
        final id = 'c${c.id}_${i.id}';
        actuales[id] = AlertaSalud(
          id: id,
          corralId: c.id,
          indiceId: i.id,
          nivel: i.nivel,
          titulo: '${c.nombre} — ${i.nombre}',
          mensaje: i.mensaje,
          recomendacion: i.recomendacion,
          inicio: ahora,
          actualizada: ahora,
        );
      }
      final edad =
          c.actualizado == null ? null : ahora.difference(c.actualizado!);
      if (servidorAlcanzable && edad != null && edad > sinDatosTras) {
        final id = 'c${c.id}_sin_datos';
        actuales[id] = AlertaSalud(
          id: id,
          corralId: c.id,
          indiceId: 'sin_datos',
          nivel: NivelIndice.riesgo,
          titulo: '${c.nombre} — Nodo sin reportar',
          mensaje:
              'El sensor no envía datos hace ${edad.inMinutes} min. Los índices pueden estar desactualizados.',
          recomendacion: 'Revisar energía y Wi-Fi del nodo.',
          inicio: ahora,
          actualizada: ahora,
        );
      }
    }

    final previas = {
      for (final a in await LocalDb.instance.alertasActivas()) a.id: a
    };

    for (final a in actuales.values) {
      final previa = previas[a.id];
      final guardar = AlertaSalud(
        id: a.id,
        corralId: a.corralId,
        indiceId: a.indiceId,
        nivel: a.nivel,
        titulo: a.titulo,
        mensaje: a.mensaje,
        recomendacion: a.recomendacion,
        inicio: previa?.inicio ?? ahora,
        actualizada: ahora,
      );
      await LocalDb.instance.guardarAlerta(guardar);
      final empeoro = previa == null || a.nivel.index > previa.nivel.index;
      if (recibeAlertas &&
          empeoro &&
          a.nivel.index >= NivelIndice.riesgo.index) {
        await _notificar(guardar);
      }
    }

    for (final p in previas.values.where((p) => !actuales.containsKey(p.id))) {
      await LocalDb.instance.resolverAlerta(p.id, ahora);
      await _notificaciones.cancel(p.idNotificacion);
    }

    activas.value = await LocalDb.instance.alertasActivas();
  }

  Future<void> _notificar(AlertaSalud a) async {
    final peligro = a.nivel == NivelIndice.peligro;
    final texto =
        a.recomendacion.isEmpty ? a.mensaje : '${a.mensaje} ${a.recomendacion}';
    await _notificaciones.show(
      a.idNotificacion,
      '${peligro ? 'PELIGRO' : 'Riesgo'}: ${a.titulo}',
      texto,
      payload: '${a.corralId}',
      NotificationDetails(
        android: AndroidNotificationDetails(
          canalId,
          canalNombre,
          channelDescription:
              'Índices de salud fuera de rango en los corrales con sensor',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.alarm,
          styleInformation: BigTextStyleInformation(texto),
        ),
      ),
    );
  }
}
