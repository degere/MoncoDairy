import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../models/models.dart';
import 'common.dart';

class AvisoTile extends StatelessWidget {
  final Aviso aviso;
  const AvisoTile({super.key, required this.aviso});

  @override
  Widget build(BuildContext context) {
    final estado = aviso.pendiente ? 'Pendiente' : 'Resuelto';
    return Semantics(
      container: true,
      label: '${aviso.titulo}. $estado. ${aviso.detalle}. ${aviso.tiempo}',
      child: ExcludeSemantics(
        child: AppCard(
          acento: aviso.pendiente ? AppColors.red : AppColors.greenLight,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            aviso.pendiente
                ? const Pill('PENDIENTE', bg: AppColors.redSoft, fg: AppColors.red, icon: Icons.error)
                : Pill(
                    aviso.resueltoTexto == null ? 'RESUELTO' : 'RESUELTO - ${aviso.resueltoTexto}',
                    bg: AppColors.greenSoft,
                    fg: AppColors.green,
                    icon: Icons.check_circle,
                  ),
            const SizedBox(height: 10),
            Text(aviso.titulo, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(aviso.detalle, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 8),
            Row(children: [
              const Icon(Icons.schedule, size: 18, color: AppColors.textMuted),
              const SizedBox(width: 6),
              Text(aviso.tiempo, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ]),
        ),
      ),
    );
  }
}
