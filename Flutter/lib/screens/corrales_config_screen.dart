import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../core/indices.dart';
import '../core/theme.dart';
import '../data/api_client.dart';
import '../data/repository.dart';
import '../data/sync_service.dart';
import '../models/models.dart';
import '../widgets/common.dart';

/// Edad de los terneros por corral (permiso editar_umbrales: administrador y veterinario).
/// La edad cambia la zona termoneutral y con ella los índices de confort y de patógenos.
/// Los umbrales científicos (ITH, amoníaco, ruido...) son fijos y están documentados.
class CorralesConfigScreen extends StatefulWidget {
  const CorralesConfigScreen({super.key});

  @override
  State<CorralesConfigScreen> createState() => _CorralesConfigScreenState();
}

class _CorralesConfigScreenState extends State<CorralesConfigScreen> {
  late Future<List<Corral>> _carga = Repository.instance.getCorrales();

  Future<void> _editar(Corral c) async {
    final ctrl = TextEditingController(text: '${c.edadDias}');
    final edad = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edad de los terneros — ${c.nombre}'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            controller: ctrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Edad típica (días)', suffixText: 'días'),
          ),
          const SizedBox(height: 8),
          Text(
            'Menos de 21 días: temperatura crítica inferior 15 °C. Desde 21 días: 10 °C.',
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text.trim())),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (edad == null || !mounted) return;
    try {
      await ApiClient.instance.put('/api/corrales/${c.id}/configuracion/', {'edad_dias': edad});
      await SyncService.instance.sincronizarAhora();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${c.nombre}: $edad días guardado.')));
      setState(() => _carga = Repository.instance.getCorrales());
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensaje)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(children: [
        const EncabezadoSub('Edad de los terneros', subtitulo: 'Define la zona de confort térmico de cada corral'),
        Expanded(
          child: FutureBuilder<List<Corral>>(
            future: _carga,
            builder: (_, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final corrales = snap.data!;
              if (corrales.isEmpty) {
                return const Center(child: Text('Todavía no hay corrales con sensores.'));
              }
              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: corrales.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) {
                  final c = corrales[i];
                  final tci = temperaturaCriticaInferior(c.edadDias);
                  return AppCard(
                    onTap: () => _editar(c),
                    child: Row(children: [
                      const IconoCuadro(FontAwesomeIcons.cow, color: AppColors.skyDeep),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(c.nombre, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
                          Text('${c.edadDias} días · confort desde ${tci.toStringAsFixed(0)} °C',
                              style: const TextStyle(fontSize: 13.5, color: AppColors.textMuted)),
                        ]),
                      ),
                      const FaIcon(FontAwesomeIcons.penToSquare, size: 18, color: AppColors.green),
                    ]),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}
