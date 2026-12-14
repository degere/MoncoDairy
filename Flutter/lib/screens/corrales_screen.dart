import 'package:flutter/material.dart';
import '../core/auth_service.dart';
import '../core/indices.dart';
import '../core/theme.dart';
import '../data/repository.dart';
import '../data/sync_service.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/salud_widgets.dart';
import 'corral_detail_screen.dart';

class CorralesScreen extends StatelessWidget {
  final String usuario;
  const CorralesScreen({super.key, required this.usuario});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              ValueListenableBuilder<SesionUsuario?>(
                valueListenable: AuthService.instance.sesion,
                builder: (_, s, __) => Text(
                  s == null
                      ? 'Hola, $usuario'
                      : 'Hola, $usuario · ${s.rolLegible}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              const ConexionBadge(),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text('Selecciona un Corral',
              style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: AppColors.green)),
        ),
        Expanded(
          // Se vuelve a leer la base local cada vez que la sincronización trae datos nuevos.
          child: ValueListenableBuilder<int>(
            valueListenable: SyncService.instance.datosVersion,
            builder: (_, version, __) => FutureBuilder<List<Corral>>(
              key: ValueKey(version),
              future: Repository.instance.getCorrales(),
              builder: (context, snap) {
                // Antes un error dejaba la rueda girando para siempre: ahora se muestra.
                if (snap.hasError) {
                  debugPrint('[CORRALES] ${snap.error}\n${snap.stackTrace}');
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('No se pudieron leer los corrales guardados:\n${snap.error}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppColors.red)),
                    ),
                  );
                }
                if (!snap.hasData)
                  return const Center(child: CircularProgressIndicator());
                // RBAC: el corral de partos solo con ver_maternidad.
                final auth = AuthService.instance;
                final corrales = [
                  for (final c in snap.data!)
                    if (!c.esMaternidad || auth.puede('ver_maternidad')) c,
                ];
                if (corrales.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Todavía no hay corrales con sensores reportando.\n'
                        'Cuando un nodo envíe su primera lectura, el corral aparecerá aquí.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                final atencion = corrales
                    .where((c) => _estadoCorral(c) != NivelIndice.optimo)
                    .length;
                return Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                    child: Row(children: [
                      Icon(
                          atencion == 0
                              ? Icons.check_circle_outline
                              : Icons.info_outline,
                          size: 16,
                          color: atencion == 0
                              ? AppColors.green
                              : AppColors.orange),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          atencion == 0
                              ? 'Todos los corrales en buen estado'
                              : '$atencion de ${corrales.length} corrales requieren atención',
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.textMuted),
                        ),
                      ),
                    ]),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: SyncService.instance.sincronizarAhora,
                      child: GridView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 1.05,
                        ),
                        itemCount: corrales.length,
                        itemBuilder: (_, i) => _CorralCard(corral: corrales[i]),
                      ),
                    ),
                  ),
                ]);
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Estado único del corral: el peor entre los índices de salud y la humedad.
NivelIndice _estadoCorral(Corral c) {
  final deHumedad = switch (c.nivelHumedad) {
    Nivel.critico => NivelIndice.riesgo,
    Nivel.alerta => NivelIndice.atencion,
    Nivel.ok => NivelIndice.optimo,
  };
  final deIndices = nivelMaximo(c.indices);
  return deIndices.index >= deHumedad.index ? deIndices : deHumedad;
}

class _CorralCard extends StatelessWidget {
  final Corral corral;
  const _CorralCard({required this.corral});

  @override
  Widget build(BuildContext context) {
    final estado = _estadoCorral(corral);
    final color = colorNivel(estado);
    return AppCard(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => CorralDetailScreen(corral: corral))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(children: [
            Expanded(
              child: Text(corral.nombre,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.green)),
            ),
            if (corral.enVivo)
              const Icon(Icons.sensors, size: 16, color: AppColors.green),
          ]),
          Column(children: [
            _fila('Humedad', fmtValor(corral.humedad, '%')),
            const SizedBox(height: 4),
            _fila('Temp', fmtValor(corral.temperatura, ' °C')),
          ]),
          Pill(textoNivel(estado), bg: color.withValues(alpha: 0.15), fg: color),
        ],
      ),
    );
  }

  Widget _fila(String label, String valor) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
        Text(valor,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      ],
    );
  }
}
