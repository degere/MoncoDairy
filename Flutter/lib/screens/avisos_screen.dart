import 'package:flutter/material.dart';
import '../core/indices.dart';
import '../core/theme.dart';
import '../data/alert_service.dart';
import '../data/local_db.dart';
import '../widgets/common.dart';
import '../widgets/salud_widgets.dart';

/// Alertas de salud reales de los corrales con sensor: activas arriba, resueltas abajo.
/// Las de nivel Riesgo/Peligro también llegan como notificación del teléfono.
class AvisosScreen extends StatelessWidget {
  const AvisosScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<AlertaSalud>>(
      valueListenable: AlertService.instance.activas,
      builder: (_, activas, __) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        children: [
          const Text('Avisos activos',
              style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: AppColors.green)),
          const SizedBox(height: 8),
          if (activas.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                  child:
                      Text('Sin alertas: todos los índices están en rango.')),
            ),
          for (final a in activas) ...[
            _TarjetaAlerta(alerta: a),
            const SizedBox(height: 10)
          ],
          const SizedBox(height: 12),
          const Text('Resueltas recientemente',
              style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          FutureBuilder<List<AlertaSalud>>(
            key: ValueKey(activas.length),
            future: LocalDb.instance.alertasResueltas(),
            builder: (_, snap) {
              final resueltas = snap.data ?? const <AlertaSalud>[];
              if (resueltas.isEmpty) {
                return const Text('Todavía no hay alertas resueltas.',
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted));
              }
              return Column(children: [
                for (final a in resueltas) ...[
                  _TarjetaAlerta(alerta: a),
                  const SizedBox(height: 10)
                ],
              ]);
            },
          ),
        ],
      ),
    );
  }
}

class _TarjetaAlerta extends StatelessWidget {
  final AlertaSalud alerta;
  const _TarjetaAlerta({required this.alerta});

  @override
  Widget build(BuildContext context) {
    final color = alerta.activa ? colorNivel(alerta.nivel) : AppColors.green;
    return AppCard(
      borderColor: alerta.activa ? color : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              child: Text(alerta.titulo,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
          const SizedBox(width: 8),
          alerta.activa
              ? Pill(textoNivel(alerta.nivel).toUpperCase(),
                  bg: color.withValues(alpha: 0.15), fg: color)
              : Pill('RESUELTA ${haceCuanto(alerta.resuelta)}',
                  bg: AppColors.greenSoft, fg: AppColors.green),
        ]),
        const SizedBox(height: 6),
        Text(alerta.mensaje, style: const TextStyle(fontSize: 13)),
        if (alerta.activa && alerta.recomendacion.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(alerta.recomendacion,
              style: TextStyle(
                  fontSize: 12, color: color, fontWeight: FontWeight.w600)),
        ],
        const SizedBox(height: 6),
        Row(children: [
          const Icon(Icons.schedule, size: 13, color: AppColors.textMuted),
          const SizedBox(width: 4),
          Text('Desde ${haceCuanto(alerta.inicio)}',
              style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
          if (alerta.activa &&
              alerta.nivel.index >= NivelIndice.riesgo.index) ...[
            const SizedBox(width: 10),
            const Icon(Icons.notifications_active,
                size: 13, color: AppColors.textMuted),
            const SizedBox(width: 2),
            const Text('Notificada',
                style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
          ],
        ]),
      ]),
    );
  }
}
