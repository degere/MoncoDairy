import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../models/models.dart';

Color nivelColor(Nivel n) => switch (n) {
      Nivel.ok => AppColors.greenLight,
      Nivel.alerta => AppColors.orange,
      Nivel.critico => AppColors.red,
    };

/// Color del texto/icono de un nivel con contraste suficiente sobre blanco.
Color nivelTexto(Nivel n) => switch (n) {
      Nivel.ok => AppColors.green,
      Nivel.alerta => AppColors.orangeDark,
      Nivel.critico => AppColors.red,
    };

Color nivelFondo(Nivel n) => switch (n) {
      Nivel.ok => AppColors.greenSoft,
      Nivel.alerta => AppColors.orangeSoft,
      Nivel.critico => AppColors.redSoft,
    };

/// El estado nunca se comunica solo con color: siempre icono + palabra.
String nivelEtiqueta(Nivel n) => switch (n) {
      Nivel.ok => 'Normal',
      Nivel.alerta => 'Atención',
      Nivel.critico => 'Peligro',
    };

IconData nivelIcono(Nivel n) => switch (n) {
      Nivel.ok => Icons.check_circle,
      Nivel.alerta => Icons.warning_amber_rounded,
      Nivel.critico => Icons.error,
    };

/// Tarjeta con sombra suave. [acento] pinta una barra de color a la izquierda (estado).
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? borderColor;
  final double borderWidth;
  final Color? color;
  final Color? acento;
  final VoidCallback? onTap;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.borderColor,
    this.borderWidth = 1,
    this.color,
    this.acento,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radio = BorderRadius.circular(18);
    return Container(
      decoration: BoxDecoration(
        borderRadius: radio,
        boxShadow: [
          BoxShadow(color: AppColors.green.withValues(alpha: 0.10), blurRadius: 14, offset: const Offset(0, 5)),
        ],
      ),
      child: Material(
        color: color ?? AppColors.card,
        borderRadius: radio,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: onTap != null ? const BoxConstraints(minHeight: kAltoTactil) : null,
            decoration: BoxDecoration(
              borderRadius: radio,
              border: Border.all(color: borderColor ?? AppColors.border, width: borderWidth),
            ),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (acento != null) Container(width: 6, color: acento),
                Expanded(child: Padding(padding: padding, child: child)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class LevelBar extends StatelessWidget {
  final double value; // 0..100
  final Color color;
  const LevelBar({super.key, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: LinearProgressIndicator(
          value: (value / 100).clamp(0.0, 1.0),
          minHeight: 10,
          backgroundColor: const Color(0xFFD6D6D6),
          valueColor: AlwaysStoppedAnimation(color),
        ),
      ),
    );
  }
}

/// Medidor circular de humedad (0-100 %) con el valor al centro.
class GaugeCircular extends StatelessWidget {
  final double valor;
  final Color color;
  final double tamano;
  final String texto;
  const GaugeCircular({super.key, required this.valor, required this.color, required this.texto, this.tamano = 72});

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: tamano,
        height: tamano,
        child: CustomPaint(
          painter: _GaugePainter(valor, color),
          child: Center(
            child: Text(texto, style: TextStyle(fontSize: tamano * 0.27, fontWeight: FontWeight.w800, color: AppColors.text)),
          ),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double valor;
  final Color color;
  _GaugePainter(this.valor, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final grosor = size.width * 0.13;
    final rect = Rect.fromLTWH(grosor / 2, grosor / 2, size.width - grosor, size.height - grosor);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = grosor
      ..color = const Color(0xFFE6E2D6);
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * (valor / 100).clamp(0.0, 1.0),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = grosor
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _GaugePainter old) => old.valor != valor || old.color != color;
}

/// Etiqueta de estado con icono opcional.
class Pill extends StatelessWidget {
  final String text;
  final Color bg;
  final Color fg;
  final IconData? icon;
  const Pill(this.text, {super.key, required this.bg, required this.fg, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 16, color: fg), const SizedBox(width: 5)],
        Flexible(child: Text(text, style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w800))),
      ]),
    );
  }
}

/// Insignia de estado de un nivel (Normal / Atención / Peligro) con icono.
class NivelPill extends StatelessWidget {
  final Nivel nivel;
  const NivelPill(this.nivel, {super.key});

  @override
  Widget build(BuildContext context) =>
      Pill(nivelEtiqueta(nivel), bg: nivelFondo(nivel), fg: nivelTexto(nivel), icon: nivelIcono(nivel));
}

/// Indicador de conexión real: depende de si llegan lecturas recientes, no es un texto fijo.
/// [sobreOscuro] lo pinta en blanco para usarlo sobre el encabezado verde.
class OnlineBadge extends StatelessWidget {
  final bool enLinea;
  final String? texto;
  final bool sobreOscuro;
  const OnlineBadge({super.key, this.enLinea = true, this.texto, this.sobreOscuro = false});

  @override
  Widget build(BuildContext context) {
    final color = sobreOscuro ? Colors.white : (enLinea ? AppColors.green : AppColors.orangeDark);
    final etiqueta = texto ?? (enLinea ? 'En línea' : 'Sin datos recientes');
    return Semantics(
      label: etiqueta,
      child: ExcludeSemantics(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(enLinea ? Icons.wifi : Icons.wifi_off, size: 18, color: color),
          const SizedBox(width: 5),
          Flexible(child: Text(etiqueta, style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w700))),
        ]),
      ),
    );
  }
}

/// Encabezado de marca: degradado verde con esquinas inferiores redondeadas y círculos suaves.
class EncabezadoMarca extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const EncabezadoMarca({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 22)});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
      child: Container(
        width: double.infinity,
        decoration: const BoxDecoration(gradient: kDegradadoMarca),
        child: Stack(children: [
          Positioned(right: -30, top: -40, child: _circulo(130, 0.07)),
          Positioned(right: 50, bottom: -50, child: _circulo(90, 0.06)),
          Padding(padding: padding, child: child),
        ]),
      ),
    );
  }

  Widget _circulo(double d, double alpha) => Container(
        width: d,
        height: d,
        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: alpha)),
      );
}

/// Título de pantalla con encabezado de marca (blanco sobre verde).
class TituloPantalla extends StatelessWidget {
  final String texto;
  final String? subtitulo;
  const TituloPantalla(this.texto, {super.key, this.subtitulo});

  @override
  Widget build(BuildContext context) {
    return EncabezadoMarca(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          width: double.infinity,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(
              header: true,
              child: Text(texto, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
            ),
            if (subtitulo != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(subtitulo!, style: const TextStyle(fontSize: 14, color: Color(0xFFD7EAD8))),
              ),
          ]),
        ),
      ),
    );
  }
}
