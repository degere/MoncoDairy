import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../core/indices.dart';
import '../core/theme.dart';
import '../data/alert_service.dart';
import '../data/sync_service.dart';
import '../models/models.dart';
import 'common.dart';

Color colorNivel(NivelIndice n) => switch (n) {
      NivelIndice.optimo => AppColors.greenLight,
      NivelIndice.atencion => AppColors.orange,
      NivelIndice.riesgo => AppColors.red,
      NivelIndice.peligro => const Color(0xFF8B0000),
    };

String textoNivel(NivelIndice n) => switch (n) {
      NivelIndice.optimo => 'Óptimo',
      NivelIndice.atencion => 'Atención',
      NivelIndice.riesgo => 'Riesgo',
      NivelIndice.peligro => 'Peligro',
    };

String haceCuanto(DateTime? t) {
  if (t == null) return 'nunca';
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 60) return 'hace ${d.inSeconds} s';
  if (d.inMinutes < 60) return 'hace ${d.inMinutes} min';
  if (d.inHours < 24) return 'hace ${d.inHours} h';
  return 'hace ${d.inDays} d';
}

/// Estado real de la conexión con Django (reemplaza el "En línea" fijo).
class ConexionBadge extends StatelessWidget {
  const ConexionBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<EstadoSync>(
      valueListenable: SyncService.instance.estado,
      builder: (_, e, __) {
        final (texto, color) = switch (e.conexion) {
          Conexion.enLinea => (
              e.sincronizando ? 'Sincronizando' : 'En línea',
              AppColors.green
            ),
          Conexion.sinConexion => ('Sin conexión', AppColors.orange),
          Conexion.desconocida => ('Conectando…', AppColors.textMuted),
        };
        return Row(mainAxisSize: MainAxisSize.min, children: [
          FaIcon(FontAwesomeIcons.solidCircle, size: 9, color: color),
          const SizedBox(width: 6),
          Text(texto,
              style: TextStyle(
                  color: color, fontSize: 12, fontWeight: FontWeight.w600)),
        ]);
      },
    );
  }
}

/// Aviso visible cuando se trabaja sin conexión o hay un problema de sesión.
class BannerSincronizacion extends StatelessWidget {
  const BannerSincronizacion({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<EstadoSync>(
      valueListenable: SyncService.instance.estado,
      builder: (_, e, __) {
        String? texto;
        if (e.conexion == Conexion.sinConexion) {
          texto = 'Sin conexión. Mostrando datos guardados en el teléfono '
              '(última sincronización ${haceCuanto(e.ultimaSync)}).';
        } else if (e.error != null) {
          texto = e.error;
        }
        if (texto == null) return const SizedBox.shrink();
        return Material(
          color: AppColors.orange.withValues(alpha: 0.15),
          child: InkWell(
            onTap: SyncService.instance.sincronizarAhora,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(children: [
                const FaIcon(FontAwesomeIcons.plugCircleXmark, size: 16, color: AppColors.orange),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(texto, style: const TextStyle(fontSize: 12))),
                const FaIcon(FontAwesomeIcons.arrowsRotate, size: 15, color: AppColors.orange),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// Franja fija con las alertas activas: se ve en todas las pestañas mientras dure la alerta.
class BannerAlertas extends StatelessWidget {
  final VoidCallback? alTocar;
  const BannerAlertas({super.key, this.alTocar});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<AlertaSalud>>(
      valueListenable: AlertService.instance.activas,
      builder: (_, activas, __) {
        if (activas.isEmpty) return const SizedBox.shrink();
        final peor = activas.first; // ordenadas por nivel descendente
        final color = colorNivel(peor.nivel);
        final extra =
            activas.length > 1 ? '  (+${activas.length - 1} más)' : '';
        return Material(
          color: color.withValues(alpha: 0.15),
          child: InkWell(
            onTap: alTocar,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(children: [
                FaIcon(FontAwesomeIcons.triangleExclamation, size: 17, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('${textoNivel(peor.nivel)}: ${peor.titulo}$extra',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: color)),
                ),
                FaIcon(FontAwesomeIcons.chevronRight, size: 14, color: color),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// Índices de salud del corral: solo aparecen los que permiten los sensores activos.
class PanelIndices extends StatelessWidget {
  final Corral corral;
  const PanelIndices({super.key, required this.corral});

  @override
  Widget build(BuildContext context) {
    final indices = corral.indices;
    final pendientes = corral.pendientes;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Text('Índices de salud del ternero',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        const Spacer(),
        if (!corral.enVivo)
          const Pill('Simulado',
              bg: Color(0xFFEDEDED), fg: AppColors.textMuted),
      ]),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final clave in corral.mediciones.keys)
          Chip(
            visualDensity: VisualDensity.compact,
            avatar: const FaIcon(FontAwesomeIcons.towerBroadcast, size: 13),
            label: Text(
              '${variablesSensor[clave]?.nombre ?? clave}: '
              '${fmtValor(corral.mediciones[clave], ' ${variablesSensor[clave]?.unidad ?? ''}', decimales: 1)}',
              style: const TextStyle(fontSize: 11),
            ),
          ),
      ]),
      const SizedBox(height: 8),
      if (indices.isEmpty)
        const Text('Ningún índice disponible con los sensores actuales.',
            style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
      // Primero lo que requiere atención; lo óptimo queda plegado para no saturar.
      for (final i in indices.where((i) => i.nivel != NivelIndice.optimo)) ...[
        _TarjetaIndice(indice: i),
        const SizedBox(height: 8),
      ],
      if (indices.any((i) => i.nivel == NivelIndice.optimo))
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            leading: const FaIcon(FontAwesomeIcons.circleCheck,
                size: 16, color: AppColors.green),
            title: Text(
                '${indices.where((i) => i.nivel == NivelIndice.optimo).length} índices en estado óptimo',
                style: const TextStyle(fontSize: 12, color: AppColors.green)),
            children: [
              for (final i in indices.where((i) => i.nivel == NivelIndice.optimo)) ...[
                _TarjetaIndice(indice: i),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      if (pendientes.isNotEmpty)
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('${pendientes.length} índices más con otros sensores',
                style:
                    const TextStyle(fontSize: 12, color: AppColors.textMuted)),
            children: [
              for (final p in pendientes)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const FaIcon(FontAwesomeIcons.circlePlus, size: 15),
                  title: Text(p.nombre, style: const TextStyle(fontSize: 12)),
                  subtitle: Text(
                      'Falta: ${p.faltan.map((v) => variablesSensor[v]?.nombre ?? v).join(', ')}',
                      style: const TextStyle(fontSize: 11)),
                ),
            ],
          ),
        ),
    ]);
  }
}

class _TarjetaIndice extends StatelessWidget {
  final ResultadoIndice indice;
  const _TarjetaIndice({required this.indice});

  @override
  Widget build(BuildContext context) {
    final color = colorNivel(indice.nivel);
    final valor = indice.unidad == '/100'
        ? '${indice.valor.toStringAsFixed(0)}/100'
        : '${indice.valor.toStringAsFixed(1)} ${indice.unidad}'.trim();
    return AppCard(
      borderColor: indice.nivel == NivelIndice.optimo ? null : color,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text(indice.nombre,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600))),
          Pill(textoNivel(indice.nivel),
              bg: color.withValues(alpha: 0.15), fg: color),
        ]),
        const SizedBox(height: 4),
        Text(valor,
            style: TextStyle(
                fontSize: 20, fontWeight: FontWeight.w700, color: color)),
        Text(indice.mensaje, style: const TextStyle(fontSize: 12)),
        for (final f in indice.factores)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text('• $f',
                style:
                    const TextStyle(fontSize: 11, color: AppColors.textMuted)),
          ),
        if (indice.recomendacion.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(indice.recomendacion,
              style: TextStyle(
                  fontSize: 12, color: color, fontWeight: FontWeight.w600)),
        ],
        const SizedBox(height: 4),
        Text('Fuente: ${indice.fuente}',
            style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
      ]),
    );
  }
}
