import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/theme.dart';
import '../data/repository.dart';
import '../models/models.dart';
import '../core/auth_service.dart';
import '../widgets/common.dart';
import '../widgets/salud_widgets.dart';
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
  bool _veIndices = false;

  @override
  void initState() {
    super.initState();
    AuthService.instance.sesionGuardada().then((s) {
      if (mounted) setState(() => _veIndices = s?.puede('ver_indices') ?? false);
    });
  }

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
          padding: const EdgeInsets.fromLTRB(8, 8, 20, 30),
          child: SafeArea(
            bottom: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                IconButton(
                  tooltip: 'Volver',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const FaIcon(FontAwesomeIcons.arrowLeft, color: Colors.white, size: 26),
                ),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(corral.nombre, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white)),
                  ),
                ),
                OnlineBadge(enLinea: corral.enVivo && !error, sobreOscuro: true),
              ]),
              Padding(
                padding: const EdgeInsets.only(left: 12, top: 4),
                child: Text('${corral.descripcion} · $estadoDatos',
                    style: const TextStyle(fontSize: 14, color: Color(0xE6FFFFFF))),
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
                      FaIcon(FontAwesomeIcons.circleExclamation, color: AppColors.red, size: 26),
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
                icono: FontAwesomeIcons.droplet,
                titulo: 'Humedad de la paja',
                fondo: nivelCardColor(nivel),
                sobre: nivelCardTexto(nivel),
                estado: Pill(nivelEtiqueta(nivel), bg: Colors.white, fg: nivelTexto(nivel), icon: nivelIcono(nivel)),
                valor: corral.humedad,
                texto: '${corral.humedad.toStringAsFixed(0)}%',
                detalle: 'Normal hasta 60%',
              ),
              const SizedBox(height: 14),
              _MedidaCard(
                icono: FontAwesomeIcons.temperatureHalf,
                titulo: 'Temperatura',
                fondo: AppColors.skyDeep,
                sobre: Colors.white,
                estado: corral.temperaturaBaja
                    ? const Pill('Baja', bg: Colors.white, fg: AppColors.blue, icon: FontAwesomeIcons.arrowDown)
                    : const Pill('Normal', bg: Colors.white, fg: AppColors.green, icon: FontAwesomeIcons.circleCheck),
                valor: (corral.temperatura / 30 * 100),
                texto: '${corral.temperatura.toStringAsFixed(0)}°',
                detalle: 'Rango óptimo: 12 a 18 °C',
              ),
              const SizedBox(height: 18),
              // RBAC: índices de salud solo con el permiso ver_indices.
              if (_veIndices) ...[
                PanelIndices(corral: corral),
                const SizedBox(height: 18),
              ],
              ElevatedButton.icon(
                icon: const FaIcon(FontAwesomeIcons.chartLine, size: 22),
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

/// Tarjeta sólida de una medida (humedad o temperatura) con medidor circular a la izquierda.
class _MedidaCard extends StatelessWidget {
  final FaIconData icono;
  final String titulo;
  final Color fondo;
  final Color sobre;
  final Widget estado;
  final double valor;
  final String texto;
  final String detalle;

  const _MedidaCard({
    required this.icono,
    required this.titulo,
    required this.fondo,
    required this.sobre,
    required this.estado,
    required this.valor,
    required this.texto,
    required this.detalle,
  });

  @override
  Widget build(BuildContext context) {
    const radio = BorderRadius.all(Radius.circular(26));
    return Semantics(
      container: true,
      label: '$titulo. $detalle.',
      child: ExcludeSemantics(
        child: Container(
          decoration: BoxDecoration(
            color: fondo,
            borderRadius: radio,
            boxShadow: [BoxShadow(color: fondo.withValues(alpha: 0.30), blurRadius: 16, offset: const Offset(0, 8))],
          ),
          child: ClipRRect(
            borderRadius: radio,
            child: Stack(children: [
              Positioned(
                right: -40,
                bottom: -50,
                child: Container(
                  width: 180,
                  height: 180,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: sobre.withValues(alpha: 0.10)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Row(children: [
                  GaugeCircular(
                    valor: valor,
                    color: sobre,
                    trackColor: sobre.withValues(alpha: 0.25),
                    textColor: sobre,
                    texto: texto,
                    tamano: 100,
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        FaIcon(icono, size: 20, color: sobre),
                        const SizedBox(width: 8),
                        Expanded(child: Text(titulo, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: sobre))),
                      ]),
                      const SizedBox(height: 10),
                      estado,
                      const SizedBox(height: 10),
                      Text(detalle, style: TextStyle(fontSize: 14.5, color: sobre.withValues(alpha: 0.92))),
                    ]),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
