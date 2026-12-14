import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/theme.dart';
import '../data/repository.dart';
import '../models/models.dart';
import '../widgets/common.dart';

class SensorDetailScreen extends StatelessWidget {
  final Corral corral;
  const SensorDetailScreen({super.key, required this.corral});

  static String _hace(int s) {
    if (s < 60) return 'hace $s s';
    if (s < 3600) return 'hace ${s ~/ 60} min';
    if (s < 86400) return 'hace ${s ~/ 3600} h';
    return 'hace ${s ~/ 86400} d';
  }

  @override
  Widget build(BuildContext context) {
    final nivel = corral.nivelHumedad;
    final textos = Theme.of(context).textTheme;
    final codigo = 'S-H-${corral.id.toString().padLeft(3, '0')}';
    final ultima = corral.antiguedadSegundos != null ? _hace(corral.antiguedadSegundos!) : 'sin lectura real';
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
                  icon: const FaIcon(FontAwesomeIcons.arrowLeft, color: Colors.white, size: 26),
                ),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: const Text('Sensor de humedad',
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
                  ),
                ),
                OnlineBadge(enLinea: corral.enVivo, sobreOscuro: true),
              ]),
              Padding(
                padding: const EdgeInsets.only(left: 12, top: 4),
                child: Text('${corral.nombre} · ${corral.descripcion}',
                    style: const TextStyle(fontSize: 14, color: Color(0xE6FFFFFF))),
              ),
            ]),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              AppCard(
                acento: nivelColor(nivel),
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  GaugeCircular(valor: corral.humedad, color: nivelColor(nivel), texto: '${corral.humedad.toStringAsFixed(0)}%', tamano: 104),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Humedad actual', style: textos.titleMedium),
                      const SizedBox(height: 8),
                      NivelPill(nivel),
                      const SizedBox(height: 8),
                      Row(children: [
                        const FaIcon(FontAwesomeIcons.clock, size: 18, color: AppColors.textMuted),
                        const SizedBox(width: 5),
                        Flexible(child: Text('Última lectura: $ultima', style: textos.bodySmall)),
                      ]),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Últimas 24 horas', style: textos.titleMedium),
                  const SizedBox(height: 4),
                  const Wrap(spacing: 16, children: [
                    Text('--- Atención: 60%', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.orangeDark)),
                    Text('--- Peligro: 75%', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.red)),
                  ]),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 190,
                    child: FutureBuilder<List<double>>(
                      future: Repository.instance.getHumedad24h(corral.id),
                      builder: (_, snap) {
                        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                        return Semantics(
                          label: 'Gráfico de humedad de las últimas 24 horas. Valor más reciente: ${corral.humedad.toStringAsFixed(0)} por ciento.',
                          child: ExcludeSemantics(child: CustomPaint(size: Size.infinite, painter: _ChartPainter(snap.data!))),
                        );
                      },
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              AppCard(
                child: Column(children: [
                  Row(children: [
                    Expanded(child: _dato(context, FontAwesomeIcons.hashtag, 'ID del sensor', codigo)),
                    Expanded(child: _dato(context, FontAwesomeIcons.microchip, 'Dispositivo', corral.dispositivo ?? 'No disponible')),
                  ]),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(child: _dato(context, FontAwesomeIcons.towerBroadcast, 'Estado de datos', corral.enVivo ? 'En vivo' : 'Sin datos recientes')),
                    Expanded(child: _dato(context, FontAwesomeIcons.clock, 'Última lectura', ultima)),
                  ]),
                ]),
              ),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _dato(BuildContext context, FaIconData icono, String label, String valor) =>
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FaIcon(icono, size: 20, color: AppColors.green),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: Theme.of(context).textTheme.bodySmall),
            Text(valor, style: Theme.of(context).textTheme.titleMedium),
          ]),
        ),
      ]);
}

/// Gráfico de línea simple (eje Y 0-100 %) con líneas de límite en 60% y 75%.
class _ChartPainter extends CustomPainter {
  final List<double> datos;
  _ChartPainter(this.datos);

  @override
  void paint(Canvas canvas, Size size) {
    if (datos.isEmpty) return;
    const left = 40.0, bottom = 22.0;
    final w = size.width - left;
    final h = size.height - bottom;
    double y(double v) => h - (v.clamp(0, 100) / 100) * h;

    final grid = Paint()
      ..color = const Color(0xFFE6E2D6)
      ..strokeWidth = 1;
    for (final v in [0, 25, 50, 75, 100]) {
      canvas.drawLine(Offset(left, y(v.toDouble())), Offset(size.width, y(v.toDouble())), grid);
      _text(canvas, '$v%', Offset(0, y(v.toDouble()) - 7), 12, AppColors.textMuted);
    }

    _dashed(canvas, Offset(left, y(75)), Offset(size.width, y(75)), AppColors.red);
    _dashed(canvas, Offset(left, y(60)), Offset(size.width, y(60)), AppColors.orangeDark);

    const horas = ['00h', '06h', '12h', '18h', '24h'];
    for (var i = 0; i < horas.length; i++) {
      _text(canvas, horas[i], Offset(left + w * i / 4 - 12, h + 4), 12, AppColors.textMuted);
    }

    final path = Path();
    for (var i = 0; i < datos.length; i++) {
      final dx = datos.length == 1 ? left : left + w * i / (datos.length - 1);
      final p = Offset(dx, y(datos[i]));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.green
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 3.5,
    );
    canvas.drawCircle(Offset(size.width, y(datos.last)), 6, Paint()..color = AppColors.red);
  }

  void _dashed(Canvas c, Offset a, Offset b, Color color) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (double x = a.dx; x < b.dx; x += 12) {
      c.drawLine(Offset(x, a.dy), Offset((x + 6).clamp(a.dx, b.dx), a.dy), p);
    }
  }

  void _text(Canvas c, String s, Offset o, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(fontSize: size, color: color)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, o);
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) => old.datos != datos;
}
