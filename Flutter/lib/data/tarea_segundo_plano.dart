import 'dart:ui' show DartPluginRegistrant;

import 'package:workmanager/workmanager.dart';

import 'sync_service.dart';

const _tareaSync = 'moncodairy-sync-alertas';

/// Punto de entrada de la tarea de segundo plano (Android WorkManager).
/// Sincroniza con Django y evalúa las alertas aunque la app esté cerrada.
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((tarea, datos) async {
    DartPluginRegistrant.ensureInitialized();
    try {
      await SyncService.instance
          .sincronizarAhora(); // incluye AlertService.evaluar()
      return true;
    } catch (_) {
      return false; // WorkManager reintenta más tarde
    }
  });
}

/// Android ejecuta tareas periódicas como mínimo cada 15 min (y puede retrasarlas
/// para ahorrar batería). Con la app abierta, la sincronización es cada 30 s.
Future<void> registrarTareaSegundoPlano() async {
  await Workmanager().initialize(callbackDispatcher);
  await Workmanager().registerPeriodicTask(
    _tareaSync,
    _tareaSync,
    frequency: const Duration(minutes: 15),
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );
}

Future<void> cancelarTareaSegundoPlano() async {
  try {
    await Workmanager().cancelByUniqueName(_tareaSync);
  } catch (_) {}
}
