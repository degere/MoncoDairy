import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/theme.dart';
import '../data/repository.dart';
import '../data/sync_service.dart';
import '../models/models.dart';
import '../widgets/common.dart';

class SensoresScreen extends StatelessWidget {
  const SensoresScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // Se vuelve a leer cuando la sincronización trae lecturas nuevas.
    return ValueListenableBuilder<int>(
      valueListenable: SyncService.instance.datosVersion,
      builder: (_, version, __) => FutureBuilder<List<Sensor>>(
        key: ValueKey(version),
        future: Repository.instance.getSensores(),
        builder: (_, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final sensores = snap.data!;
          int cuenta(EstadoSensor e) => sensores.where((s) => s.estado == e).length;
          final ok = cuenta(EstadoSensor.activo);
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TituloPantalla('Estado de los sensores', subtitulo: '${sensores.length} sensores instalados · $ok funcionando'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
              child: Row(children: [
                _Conteo(cuenta(EstadoSensor.activo), 'Activos', AppColors.greenSoft, AppColors.green, FontAwesomeIcons.circleCheck),
                const SizedBox(width: 8),
                _Conteo(cuenta(EstadoSensor.revisar), 'A revisar', AppColors.orangeSoft, AppColors.orangeDark, FontAwesomeIcons.triangleExclamation),
                const SizedBox(width: 8),
                _Conteo(cuenta(EstadoSensor.inactivo), 'Inactivos', const Color(0xFFEAEEEA), AppColors.textMuted, FontAwesomeIcons.circlePause),
              ]),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                itemCount: sensores.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) => _SensorTile(sensor: sensores[i]),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class _Conteo extends StatelessWidget {
  final int cantidad;
  final String etiqueta;
  final Color bg;
  final Color fg;
  final FaIconData icono;
  const _Conteo(this.cantidad, this.etiqueta, this.bg, this.fg, this.icono);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        container: true,
        label: '$cantidad $etiqueta',
        child: ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              FaIcon(icono, size: 20, color: fg),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('$cantidad', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: fg, height: 1.1)),
                  Text(etiqueta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: fg)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _SensorTile extends StatelessWidget {
  final Sensor sensor;
  const _SensorTile({required this.sensor});

  /// Icono y color según lo que mide el sensor (el nombre trae la variable).
  static (FaIconData, Color) _apariencia(String nombre) {
    final n = nombre.toLowerCase();
    if (n.contains('cama')) return (FontAwesomeIcons.bed, AppColors.soil);
    if (n.contains('humedad')) return (FontAwesomeIcons.droplet, AppColors.skyDeep);
    if (n.contains('luz')) return (FontAwesomeIcons.sun, const Color(0xFFE0A800));
    if (n.contains('ruido')) return (FontAwesomeIcons.volumeHigh, const Color(0xFF7E57C2));
    if (n.contains('amon') || n.contains('carbono') || n.contains('co2')) return (FontAwesomeIcons.smog, const Color(0xFF607D8B));
    if (n.contains('velocidad')) return (FontAwesomeIcons.wind, AppColors.skyDeep);
    return (FontAwesomeIcons.temperatureHalf, const Color(0xFFE98A2E));
  }

  @override
  Widget build(BuildContext context) {
    final revisar = sensor.estado == EstadoSensor.revisar;
    final estado = switch (sensor.estado) {
      EstadoSensor.activo => const Pill('Activo', bg: AppColors.greenSoft, fg: AppColors.green, icon: FontAwesomeIcons.circleCheck),
      EstadoSensor.inactivo => const Pill('Inactivo', bg: Color(0xFFEAEEEA), fg: AppColors.textMuted, icon: FontAwesomeIcons.circlePause),
      EstadoSensor.revisar => const Pill('Revisar', bg: AppColors.orangeSoft, fg: AppColors.orangeDark, icon: FontAwesomeIcons.triangleExclamation),
    };
    final etiqueta = switch (sensor.estado) {
      EstadoSensor.activo => 'activo',
      EstadoSensor.inactivo => 'inactivo',
      EstadoSensor.revisar => 'requiere revisión',
    };
    final (icono, fondoIcono) = _apariencia(sensor.nombre);
    return Semantics(
      container: true,
      label: '${sensor.nombre}, código ${sensor.codigo}, $etiqueta',
      child: ExcludeSemantics(
        child: AppCard(
          borderColor: revisar ? AppColors.orange : null,
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: fondoIcono, borderRadius: BorderRadius.circular(14)),
              child: FaIcon(icono, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 12),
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
