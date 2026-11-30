import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../data/repository.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'sensor_detail_screen.dart';

class CorralDetailScreen extends StatefulWidget {
  final Corral corral;
  const CorralDetailScreen({super.key, required this.corral});

  @override
  State<CorralDetailScreen> createState() => _CorralDetailScreenState();
}

class _CorralDetailScreenState extends State<CorralDetailScreen> {
  // Una sola suscripcion durante la vida de la pantalla.
  late final Stream<Corral> _stream = Repository.instance.watchCorral(widget.corral);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Corral>(
      stream: _stream,
      initialData: widget.corral,
      builder: (context, snap) => _contenido(context, snap.data ?? widget.corral, snap.hasError),
    );
  }

  static String _hace(int s) {
    if (s < 60) return '$s s';
    if (s < 3600) return '${s ~/ 60} min';
    if (s < 86400) return '${s ~/ 3600} h';
    return '${s ~/ 86400} d';
  }

  Widget _contenido(BuildContext context, Corral corral, bool error) {
    final nivel = corral.nivelHumedad;
    final critico = nivel == Nivel.critico;
    final textos = Theme.of(context).textTheme;
    final estadoDatos = error
        ? 'Sin conexión: se muestra el último dato recibido'
        : corral.enVivo
            ? 'En tiempo real · ${corral.dispositivo ?? 'sensor'}'
            : corral.antiguedadSegundos != null
                ? 'Sin datos recientes · última lectura hace ${_hace(corral.antiguedadSegundos!)}'
                : 'Datos simulados';
    return Scaffold(
      body: Column(children: [
        EncabezadoMarca(
          padding: const EdgeInsets.fromLTRB(8, 8, 20, 20),
          child: SafeArea(
            bottom: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                IconButton(
                  tooltip: 'Volver',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back, color: Colors.white, size: 26),
                ),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(corral.nombre, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
                  ),
                ),
                OnlineBadge(enLinea: corral.enVivo && !error, sobreOscuro: true),
              ]),
              Padding(
                padding: const EdgeInsets.only(left: 12, top: 4),
                child: Text('${corral.descripcion} · $estadoDatos',
                    style: const TextStyle(fontSize: 14, color: Color(0xFFD7EAD8))),
              ),
            ]),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (critico) ...[
                AppCard(
                  color: AppColors.redSoft,
                  borderColor: AppColors.red,
                  borderWidth: 1.5,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Row(children: [
                      Icon(Icons.error, color: AppColors.red, size: 26),
                      SizedBox(width: 8),
                      Expanded(
                          child: Text('Humedad muy alta',
                              style: TextStyle(color: AppColors.red, fontSize: 19, fontWeight: FontWeight.w800))),
                    ]),
                    const SizedBox(height: 6),
                    Text('La humedad está en ${corral.humedad.toStringAsFixed(0)}% (máximo seguro: 60%).', style: textos.bodyMedium),
                    const SizedBox(height: 6),
                    Text('Qué hacer: revisa la cama y cambia la paja si está húmeda.',
                        style: textos.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                  ]),
                ),
                const SizedBox(height: 14),
              ],
              _MedidaCard(
                icono: Icons.water_drop,
                titulo: 'Humedad de la paja',
                estado: NivelPill(nivel),
                gauge: GaugeCircular(
                    valor: corral.humedad, color: nivelColor(nivel), texto: '${corral.humedad.toStringAsFixed(0)}%', tamano: 96),
                detalle: 'Normal hasta 60%',
              ),
              const SizedBox(height: 14),
              _MedidaCard(
                icono: Icons.thermostat,
                titulo: 'Temperatura',
                estado: corral.temperaturaBaja
                    ? const Pill('Baja', bg: AppColors.blueSoft, fg: AppColors.blue, icon: Icons.arrow_downward)
                    : const Pill('Normal', bg: AppColors.greenSoft, fg: AppColors.green, icon: Icons.check_circle),
                gauge: GaugeCircular(
                    valor: (corral.temperatura / 30 * 100),
                    color: AppColors.blue,
                    texto: '${corral.temperatura.toStringAsFixed(0)}°',
                    tamano: 96),
                detalle: 'Rango óptimo: 12 a 18 °C',
              ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                icon: const Icon(Icons.show_chart, size: 24),
                label: const Text('Ver detalle del sensor'),
                onPressed: () =>
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => SensorDetailScreen(corral: corral))),
              ),
            ],
          ),
        ),
      ]),
    );
  }
}

class _MedidaCard extends StatelessWidget {
  final IconData icono;
  final String titulo;
  final Widget estado;
  final Widget gauge;
  final String detalle;

  const _MedidaCard({
    required this.icono,
    required this.titulo,
    required this.estado,
    required this.gauge,
    required this.detalle,
  });

  @override
  Widget build(BuildContext context) {
    final textos = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: '$titulo. $detalle.',
      child: ExcludeSemantics(
        child: AppCard(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            gauge,
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(icono, size: 22, color: AppColors.blue),
                  const SizedBox(width: 6),
                  Expanded(child: Text(titulo, style: textos.titleMedium)),
                ]),
                const SizedBox(height: 8),
                estado,
                const SizedBox(height: 8),
                Text(detalle, style: textos.bodySmall),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
