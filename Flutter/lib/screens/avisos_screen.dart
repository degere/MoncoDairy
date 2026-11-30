import 'dart:async';

import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../data/repository.dart';
import '../models/models.dart';
import '../widgets/aviso_tile.dart';
import '../widgets/common.dart';

/// Avisos activos (pendientes). Se vuelven a consultar cada 30 s para que una alerta nueva
/// aparezca sin tener que reiniciar la app (antes se leian una sola vez al abrir).
class AvisosScreen extends StatefulWidget {
  const AvisosScreen({super.key});

  @override
  State<AvisosScreen> createState() => _AvisosScreenState();
}

class _AvisosScreenState extends State<AvisosScreen> {
  late Future<List<Aviso>> _avisos = Repository.instance.getAvisos();
  List<Aviso>? _ultimos;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _recargar());
  }

  void _recargar() {
    if (!mounted) return;
    setState(() => _avisos = Repository.instance.getAvisos());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const TituloPantalla('Avisos activos', subtitulo: 'Se actualizan solos cada 30 segundos'),
      Expanded(
        child: RefreshIndicator(
          onRefresh: () async {
            _recargar();
            await _avisos;
          },
          child: FutureBuilder<List<Aviso>>(
            future: _avisos,
            builder: (_, snap) {
              if (snap.hasData) _ultimos = snap.data;
              final datos = snap.data ?? _ultimos;
              if (datos == null) return const Center(child: CircularProgressIndicator());
              final pendientes = datos.where((a) => a.pendiente).toList();
              if (pendientes.isEmpty) {
                return ListView(children: [
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(children: [
                      const Icon(Icons.check_circle, size: 60, color: AppColors.green),
                      const SizedBox(height: 12),
                      Text('Todo en orden', style: Theme.of(context).textTheme.titleLarge),
                      Text('No hay avisos pendientes.', style: Theme.of(context).textTheme.bodyLarge),
                    ]),
                  ),
                ]);
              }
              return ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                itemCount: pendientes.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) => AvisoTile(aviso: pendientes[i]),
              );
            },
          ),
        ),
      ),
    ]);
  }
}