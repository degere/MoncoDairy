import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/theme.dart';
import '../data/api_repository.dart';
import '../data/repository.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'corral_detail_screen.dart';

class CorralesScreen extends StatefulWidget {
  final String usuario;
  const CorralesScreen({super.key, required this.usuario});

  @override
  State<CorralesScreen> createState() => _CorralesScreenState();
}

class _CorralesScreenState extends State<CorralesScreen> {
  // El stream se crea una sola vez: crearlo en build() reabriria la suscripcion en cada rebuild.
  late Stream<List<Corral>> _corrales = Repository.instance.watchCorrales();

  void _reintentar() => setState(() => _corrales = Repository.instance.watchCorrales());

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Corral>>(
      stream: _corrales,
      builder: (context, snap) {
        final corrales = snap.data;
        // La insignia refleja la conexión real: hay lecturas en vivo y no hay error.
        final enLinea = !snap.hasError && (corrales?.any((c) => c.enVivo) ?? false);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Encabezado(usuario: widget.usuario, corrales: corrales, enLinea: enLinea),
            Expanded(child: _cuerpo(context, snap)),
          ],
        );
      },
    );
  }

  Widget _cuerpo(BuildContext context, AsyncSnapshot<List<Corral>> snap) {
    if (snap.hasError) return _ErrorConexion(error: snap.error!, onReintentar: _reintentar);
    if (!snap.hasData) return const Center(child: CircularProgressIndicator());
    final corrales = snap.data!;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      itemCount: corrales.length,
      separatorBuilder: (_, __) => const SizedBox(height: 14),
      itemBuilder: (_, i) => _CorralCard(corral: corrales[i]),
    );
  }
}

class _Encabezado extends StatelessWidget {
  final String usuario;
  final List<Corral>? corrales;
  final bool enLinea;
  const _Encabezado({required this.usuario, required this.corrales, required this.enLinea});

  @override
  Widget build(BuildContext context) {
    final lista = corrales ?? const <Corral>[];
    int cuenta(Nivel n) => lista.where((c) => c.nivelHumedad == n).length;
    final nombre = usuario.contains('@') ? usuario.split('@').first : usuario;
    return EncabezadoMarca(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
      child: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text('Hola, $nombre', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Color(0xE6FFFFFF))),
              OnlineBadge(enLinea: enLinea),
            ],
          ),
          const SizedBox(height: 6),
          Semantics(
            header: true,
            child: const Text('Estado de tus corrales',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: Colors.white)),
          ),
          if (corrales != null) ...[
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: _Resumen(cuenta(Nivel.ok), 'Normales', Nivel.ok)),
              const SizedBox(width: 10),
              Expanded(child: _Resumen(cuenta(Nivel.alerta), 'Atención', Nivel.alerta)),
              const SizedBox(width: 10),
              Expanded(child: _Resumen(cuenta(Nivel.critico), 'Peligro', Nivel.critico)),
            ]),
          ],
        ]),
      ),
    );
  }
}

class _Resumen extends StatelessWidget {
  final int cantidad;
  final String etiqueta;
  final Nivel nivel;
  const _Resumen(this.cantidad, this.etiqueta, this.nivel);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$cantidad corrales $etiqueta',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.10), blurRadius: 10, offset: const Offset(0, 4))],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: nivelFondo(nivel), shape: BoxShape.circle),
                child: FaIcon(nivelIcono(nivel), size: 14, color: nivelTexto(nivel)),
              ),
              const SizedBox(width: 8),
              Text('$cantidad', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: AppColors.text, height: 1.1)),
            ]),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(etiqueta, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textMuted)),
            ),
          ]),
        ),
      ),
    );
  }
}

class _ErrorConexion extends StatelessWidget {
  final Object error;
  final VoidCallback onReintentar;
  const _ErrorConexion({required this.error, required this.onReintentar});

  @override
  Widget build(BuildContext context) {
    final e = error;
    final mensaje = e is ApiException ? e.mensaje : 'No se pudo conectar con los sensores.';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const FaIcon(FontAwesomeIcons.plugCircleXmark, size: 56, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text(mensaje, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
            const SizedBox(height: 16),
            OutlinedButton.icon(onPressed: onReintentar, icon: const FaIcon(FontAwesomeIcons.arrowsRotate), label: const Text('Reintentar')),
          ],
        ),
      ),
    );
  }
}

/// Tarjeta sólida de color según el estado del corral (verde pasto / amarillo sol / rojo tierra),
/// con un círculo decorativo al fondo, como en las tarjetas de la referencia.
class _CorralCard extends StatelessWidget {
  final Corral corral;
  const _CorralCard({required this.corral});

  @override
  Widget build(BuildContext context) {
    final nivel = corral.nivelHumedad;
    final fondo = nivelCardColor(nivel);
    final sobre = nivelCardTexto(nivel);
    final estadoDatos = corral.enVivo ? 'En vivo' : (corral.antiguedadSegundos != null ? 'Sin datos recientes' : 'Datos simulados');
    const radio = BorderRadius.all(Radius.circular(26));
    return Semantics(
      button: true,
      label: '${corral.nombre}. Humedad ${corral.humedad.toStringAsFixed(0)} por ciento, ${nivelEtiqueta(nivel)}. '
          'Temperatura ${corral.temperatura.toStringAsFixed(1)} grados. $estadoDatos. Toca para ver el detalle.',
      child: ExcludeSemantics(
        child: Container(
          decoration: BoxDecoration(
            borderRadius: radio,
            boxShadow: [BoxShadow(color: fondo.withValues(alpha: 0.30), blurRadius: 16, offset: const Offset(0, 8))],
          ),
          child: Material(
            color: fondo,
            borderRadius: radio,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CorralDetailScreen(corral: corral))),
              child: Stack(children: [
                Positioned(
                  right: -36,
                  bottom: -46,
                  child: Container(
                    width: 170,
                    height: 170,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: sobre.withValues(alpha: 0.10)),
                  ),
                ),
                Positioned(
                  right: 70,
                  top: -30,
                  child: Container(
                    width: 70,
                    height: 70,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: sobre.withValues(alpha: 0.08)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(corral.nombre, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: sobre)),
                        const SizedBox(height: 2),
                        Text('${corral.temperatura.toStringAsFixed(1)}°C', style: kEstiloCifra.copyWith(color: sobre, fontSize: 38)),
                        const SizedBox(height: 8),
                        Row(children: [
                          Flexible(child: Pill(nivelEtiqueta(nivel), bg: Colors.white, fg: nivelTexto(nivel), icon: nivelIcono(nivel))),
                          const SizedBox(width: 8),
                          Flexible(child: Text(estadoDatos, style: TextStyle(fontSize: 13.5, color: sobre.withValues(alpha: 0.9)))),
                        ]),
                      ]),
                    ),
                    const SizedBox(width: 12),
                    Column(mainAxisSize: MainAxisSize.min, children: [
                      GaugeCircular(
                        valor: corral.humedad,
                        color: sobre,
                        trackColor: sobre.withValues(alpha: 0.25),
                        textColor: sobre,
                        texto: '${corral.humedad.toStringAsFixed(0)}%',
                        tamano: 80,
                      ),
                      const SizedBox(height: 4),
                      Text('Humedad', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: sobre.withValues(alpha: 0.9))),
                    ]),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
