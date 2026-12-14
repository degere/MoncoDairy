import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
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
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const TituloPantalla('Avisos activos', subtitulo: 'Se actualizan solos con cada sincronización'),
      Expanded(
        child: ValueListenableBuilder<List<AlertaSalud>>(
          valueListenable: AlertService.instance.activas,
          builder: (_, activas, __) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            children: [
              if (activas.isEmpty) const _TodoEnOrden(),
              for (final a in activas) ...[_TarjetaAlerta(alerta: a), const SizedBox(height: 10)],
              const SizedBox(height: 8),
              Text('Resueltas recientemente', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              FutureBuilder<List<AlertaSalud>>(
                key: ValueKey(activas.length),
                future: LocalDb.instance.alertasResueltas(),
                builder: (_, snap) {
                  final resueltas = snap.data ?? const <AlertaSalud>[];
                  if (resueltas.isEmpty) {
                    return Text('Todavía no hay alertas resueltas.', style: Theme.of(context).textTheme.bodySmall);
                  }
                  return Column(children: [
                    for (final a in resueltas) ...[_TarjetaAlerta(alerta: a), const SizedBox(height: 10)],
                  ]);
                },
              ),
            ],
          ),
        ),
      ),
    ]);
  }
}

class _TodoEnOrden extends StatelessWidget {
  const _TodoEnOrden();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 32, 16, 24),
      child: Column(children: [
        Container(
          width: 88,
          height: 88,
          alignment: Alignment.center,
          decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.greenSoft),
          child: const FaIcon(FontAwesomeIcons.check, size: 48, color: AppColors.green),
        ),
        const SizedBox(height: 18),
        Text('Todo en orden', style: Theme.of(context).textTheme.titleLarge?.copyWith(color: AppColors.text)),
        const SizedBox(height: 4),
        Text('Todos los índices de salud están en rango.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppColors.textMuted)),
      ]),
    );
  }
}

FaIconData _iconoNivel(NivelIndice n) => switch (n) {
      NivelIndice.optimo => FontAwesomeIcons.circleCheck,
      NivelIndice.atencion => FontAwesomeIcons.triangleExclamation,
      _ => FontAwesomeIcons.circleExclamation,
    };

class _TarjetaAlerta extends StatelessWidget {
  final AlertaSalud alerta;
  const _TarjetaAlerta({required this.alerta});

  @override
  Widget build(BuildContext context) {
    final activa = alerta.activa;
    final color = activa ? colorNivel(alerta.nivel) : AppColors.green;
    final estado = activa ? textoNivel(alerta.nivel) : 'Resuelta ${haceCuanto(alerta.resuelta)}';
    return Semantics(
      container: true,
      label: '${alerta.titulo}. $estado. ${alerta.mensaje}',
      child: ExcludeSemantics(
        child: AppCard(
          acento: activa ? color : null,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16)),
              child: FaIcon(activa ? _iconoNivel(alerta.nivel) : FontAwesomeIcons.check, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(alerta.titulo, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(alerta.mensaje, style: Theme.of(context).textTheme.bodyMedium),
                if (activa && alerta.recomendacion.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(alerta.recomendacion, style: TextStyle(fontSize: 14, color: color, fontWeight: FontWeight.w700)),
                ],
                const SizedBox(height: 10),
                Row(children: [
                  const FaIcon(FontAwesomeIcons.clock, size: 15, color: AppColors.textMuted),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'Desde ${haceCuanto(alerta.inicio)}'
                      '${activa && alerta.nivel.index >= NivelIndice.riesgo.index ? ' · notificada' : ''}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  Flexible(
                    child: Pill(estado,
                        bg: activa ? color.withValues(alpha: 0.15) : AppColors.greenSoft,
                        fg: activa ? color : AppColors.green,
                        icon: activa ? _iconoNivel(alerta.nivel) : FontAwesomeIcons.circleCheck),
                  ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
