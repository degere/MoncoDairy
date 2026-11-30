import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../data/repository.dart';
import '../models/models.dart';
import '../widgets/common.dart';

class SensoresScreen extends StatelessWidget {
  const SensoresScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Sensor>>(
      future: Repository.instance.getSensores(),
      builder: (_, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final sensores = snap.data!;
        final ok = sensores.where((s) => s.estado == EstadoSensor.activo).length;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          TituloPantalla('Estado de los sensores', subtitulo: '${sensores.length} sensores instalados · $ok funcionando'),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              itemCount: sensores.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) => _SensorTile(sensor: sensores[i]),
            ),
          ),
        ]);
      },
    );
  }
}

class _SensorTile extends StatelessWidget {
  final Sensor sensor;
  const _SensorTile({required this.sensor});

  @override
  Widget build(BuildContext context) {
    final revisar = sensor.estado == EstadoSensor.revisar;
    final estado = switch (sensor.estado) {
      EstadoSensor.activo => const Pill('Activo', bg: AppColors.greenSoft, fg: AppColors.green, icon: Icons.check_circle),
      EstadoSensor.inactivo => const Pill('Inactivo', bg: Color(0xFFEDEDED), fg: AppColors.textMuted, icon: Icons.pause_circle),
      EstadoSensor.revisar => const Pill('Revisar', bg: AppColors.orangeSoft, fg: AppColors.orangeDark, icon: Icons.warning_amber_rounded),
    };
    final etiqueta = switch (sensor.estado) {
      EstadoSensor.activo => 'activo',
      EstadoSensor.inactivo => 'inactivo',
      EstadoSensor.revisar => 'requiere revisión',
    };
    return Semantics(
      container: true,
      label: '${sensor.nombre}, código ${sensor.codigo}, $etiqueta',
      child: ExcludeSemantics(
        child: AppCard(
          color: revisar ? AppColors.orangeSoft : null,
          borderColor: revisar ? AppColors.orangeDark : null,
          borderWidth: revisar ? 2 : 1.5,
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(sensor.nombre, style: Theme.of(context).textTheme.titleMedium),
                Text(sensor.codigo, style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
            const SizedBox(width: 8),
            estado,
          ]),
        ),
      ),
    );
  }
}
