import 'package:flutter/material.dart';
import '../core/indices.dart';
import '../core/theme.dart';
import '../models/models.dart';
import 'common.dart';

/// Índices de salud del ternero (riesgo de patógenos, ITH, confort térmico...) calculados en el teléfono.
Color colorNivel(NivelIndice n) => switch (n) {
      NivelIndice.optimo => AppColors.greenLight,
      NivelIndice.atencion => AppColors.orange,
      NivelIndice.riesgo => AppColors.red,
      NivelIndice.peligro => const Color(0xFF8B0000),
    };

String textoNivel(NivelIndice n) => switch (n) {
      NivelIndice.optimo => '├ôptimo',
      NivelIndice.atencion => 'Atenci├│n',
      NivelIndice.riesgo => 'Riesgo',
      NivelIndice.peligro => 'Peligro',
    };


class PanelIndices extends StatelessWidget {
  final Corral corral;
  const PanelIndices({super.key, required this.corral});

  @override
  Widget build(BuildContext context) {
    final indices = corral.indices;
    final pendientes = corral.pendientes;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Text('├ìNDICES DE SALUD DEL TERNERO',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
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
            avatar: const Icon(Icons.sensors, size: 16),
            label: Text(
              '${variablesSensor[clave]?.nombre ?? clave}: '
              '${fmtValor(corral.mediciones[clave], ' ${variablesSensor[clave]?.unidad ?? ''}', decimales: 1)}',
              style: const TextStyle(fontSize: 11),
            ),
          ),
      ]),
      const SizedBox(height: 8),
      if (indices.isEmpty)
        const Text('Ning├║n ├¡ndice disponible con los sensores actuales.',
            style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
      // Primero lo que requiere atenci├│n; lo ├│ptimo queda plegado para no saturar.
      for (final i in indices.where((i) => i.nivel != NivelIndice.optimo)) ...[
        _TarjetaIndice(indice: i),
        const SizedBox(height: 8),
      ],
      if (indices.any((i) => i.nivel == NivelIndice.optimo))
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            leading: const Icon(Icons.check_circle_outline,
                size: 18, color: AppColors.green),
            title: Text(
                '${indices.where((i) => i.nivel == NivelIndice.optimo).length} ├¡ndices en estado ├│ptimo',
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
            title: Text('${pendientes.length} ├¡ndices m├ís con otros sensores',
                style:
                    const TextStyle(fontSize: 12, color: AppColors.textMuted)),
            children: [
              for (final p in pendientes)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.add_circle_outline, size: 18),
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
            child: Text('ÔÇó $f',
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
