import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/theme.dart';
import '../models/models.dart';
import 'common.dart';

/// Tarjeta de un aviso: icono de estado a la izquierda, título + detalle al centro y la hora abajo.
class AvisoTile extends StatelessWidget {
  final Aviso aviso;
  const AvisoTile({super.key, required this.aviso});

  @override
  Widget build(BuildContext context) {
    final pendiente = aviso.pendiente;
    final estado = pendiente ? 'Pendiente' : 'Resuelto';
    final fg = pendiente ? AppColors.red : AppColors.green;
    final bg = pendiente ? AppColors.redSoft : AppColors.greenSoft;
    return Semantics(
      container: true,
      label: '${aviso.titulo}. $estado. ${aviso.detalle}. ${aviso.tiempo}',
      child: ExcludeSemantics(
        child: AppCard(
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: fg, borderRadius: BorderRadius.circular(16)),
              child: FaIcon(pendiente ? FontAwesomeIcons.triangleExclamation : FontAwesomeIcons.check, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(aviso.titulo, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(aviso.detalle, style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 10),
                Row(children: [
                  const FaIcon(FontAwesomeIcons.clock, size: 16, color: AppColors.textMuted),
                  const SizedBox(width: 5),
                  Expanded(child: Text(aviso.tiempo, style: Theme.of(context).textTheme.bodySmall)),
                  Pill(estado, bg: bg, fg: fg),
                ]),
                if (!pendiente && aviso.resueltoTexto != null) ...[
                  const SizedBox(height: 6),
                  Row(children: [
                    FaIcon(FontAwesomeIcons.circleCheck, size: 16, color: fg),
                    const SizedBox(width: 5),
                    Text('Resuelto ${aviso.resueltoTexto!.toLowerCase()}',
                        style: TextStyle(fontSize: 14, color: fg, fontWeight: FontWeight.w600)),
                  ]),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
