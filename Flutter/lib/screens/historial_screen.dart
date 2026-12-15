import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../data/alert_service.dart';
import '../data/repository.dart';
import '../models/models.dart';
import '../widgets/aviso_tile.dart';
import '../widgets/common.dart';

class HistorialScreen extends StatefulWidget {
  const HistorialScreen({super.key});

  @override
  State<HistorialScreen> createState() => _HistorialScreenState();
}

class _HistorialScreenState extends State<HistorialScreen> {
  int _filtro = 0; // 0 todos, 1 pendientes, 2 resueltos
  static const _filtros = ['Todos', 'Pendientes', 'Resueltos'];

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const TituloPantalla('Historial de avisos'),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: List.generate(_filtros.length, (i) {
              final activo = _filtro == i;
              return Expanded(
                child: Semantics(
                  button: true,
                  selected: activo,
                  label: 'Filtrar: ${_filtros[i]}',
                  child: ExcludeSemantics(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _filtro = i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: activo ? AppColors.green : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _filtros[i],
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: activo ? Colors.white : AppColors.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
      Expanded(
        // Se recarga cuando cambian las alertas activas (alertas reales guardadas en el teléfono).
        child: ValueListenableBuilder<List<AlertaSalud>>(
          valueListenable: AlertService.instance.activas,
          builder: (_, activas, __) => FutureBuilder<List<Aviso>>(
            key: ValueKey(Object.hashAll(activas.map((a) => a.id))),
            future: Repository.instance.getAvisos(),
            builder: (_, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final lista = snap.data!.where((a) {
                if (_filtro == 1) return a.pendiente;
                if (_filtro == 2) return !a.pendiente;
                return true;
              }).toList();
              if (lista.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No hay avisos en este filtro.', style: TextStyle(color: AppColors.textMuted)),
                  ),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                itemCount: lista.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) => AvisoTile(aviso: lista[i]),
              );
            },
          ),
        ),
      ),
    ]);
  }
}
