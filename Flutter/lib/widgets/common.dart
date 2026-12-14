import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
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

FaIconData nivelIcono(Nivel n) => switch (n) {
      Nivel.ok => FontAwesomeIcons.circleCheck,
      Nivel.alerta => FontAwesomeIcons.triangleExclamation,
      Nivel.critico => FontAwesomeIcons.circleExclamation,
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
    final radio = BorderRadius.circular(16);
    return Container(
      decoration: BoxDecoration(
        borderRadius: radio,
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 8, offset: const Offset(0, 2)),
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
                if (acento != null) Container(width: 4, color: acento),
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
          backgroundColor: const Color(0xFFE3EAE4),
          valueColor: AlwaysStoppedAnimation(color),
        ),
      ),
    );
  }
}

/// Colores de tarjeta sólida por nivel (estilo campo): verde pasto, amarillo sol, rojo tierra.
Color nivelCardColor(Nivel n) => switch (n) {
      Nivel.ok => const Color(0xFF27914F),
      Nivel.alerta => AppColors.sun,
      Nivel.critico => const Color(0xFFC8432F),
    };

/// Color de texto/iconos sobre [nivelCardColor] (el amarillo lleva texto oscuro para mantener contraste).
Color nivelCardTexto(Nivel n) => n == Nivel.alerta ? const Color(0xFF3B2A00) : Colors.white;

/// Medidor circular de humedad (0-100 %) con el valor al centro.
class GaugeCircular extends StatelessWidget {
  final double valor;
  final Color color;
  final double tamano;
  final String texto;
  final Color trackColor;
  final Color textColor;
  const GaugeCircular({
    super.key,
    required this.valor,
    required this.color,
    required this.texto,
    this.tamano = 72,
    this.trackColor = const Color(0xFFE3EAE4),
    this.textColor = AppColors.text,
  });

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: tamano,
        height: tamano,
        child: CustomPaint(
          painter: _GaugePainter(valor, color, trackColor),
          child: Center(
            child: Text(texto, style: TextStyle(fontSize: tamano * 0.27, fontWeight: FontWeight.w800, color: textColor)),
          ),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double valor;
  final Color color;
  final Color track;
  _GaugePainter(this.valor, this.color, this.track);

  @override
  void paint(Canvas canvas, Size size) {
    final grosor = size.width * 0.13;
    final rect = Rect.fromLTWH(grosor / 2, grosor / 2, size.width - grosor, size.height - grosor);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = grosor
      ..color = track;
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
  bool shouldRepaint(covariant _GaugePainter old) => old.valor != valor || old.color != color || old.track != track;
}

/// Etiqueta de estado con icono opcional.
class Pill extends StatelessWidget {
  final String text;
  final Color bg;
  final Color fg;
  final FaIconData? icon;
  const Pill(this.text, {super.key, required this.bg, required this.fg, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[FaIcon(icon, size: 16, color: fg), const SizedBox(width: 5)],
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
/// Va dentro de una píldora blanca para leerse bien sobre el encabezado verde.
class OnlineBadge extends StatelessWidget {
  final bool enLinea;
  final String? texto;
  final bool sobreOscuro;
  const OnlineBadge({super.key, this.enLinea = true, this.texto, this.sobreOscuro = false});

  @override
  Widget build(BuildContext context) {
    final color = enLinea ? AppColors.green : AppColors.orangeDark;
    final etiqueta = texto ?? (enLinea ? 'En línea' : 'Sin datos recientes');
    return Semantics(
      label: etiqueta,
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.94), borderRadius: BorderRadius.circular(20)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            FaIcon(enLinea ? FontAwesomeIcons.wifi : FontAwesomeIcons.plugCircleXmark, size: 15, color: color),
            const SizedBox(width: 6),
            Flexible(child: Text(etiqueta, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w800))),
          ]),
        ),
      ),
    );
  }
}

/// Encabezado de marca: verde pasto con sol y colinas dibujadas al fondo, esquinas inferiores muy redondeadas.
/// El texto que va encima es blanco.
class EncabezadoMarca extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const EncabezadoMarca({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 22)});

  @override
  Widget build(BuildContext context) {
    const radio = BorderRadius.vertical(bottom: Radius.circular(32));
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        borderRadius: radio,
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2A9A58), AppColors.green]),
      ),
      child: ClipRRect(
        borderRadius: radio,
        child: CustomPaint(
          painter: _PaisajePainter(),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Sol, nubes y dos colinas con surcos de cultivo. Todo con transparencias para no pelear con el texto.
class _PaisajePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final sol = Offset(s.width * 0.86, s.height * 0.30);
    canvas.drawCircle(sol, 46, Paint()..color = AppColors.sun.withValues(alpha: 0.20));
    canvas.drawCircle(sol, 30, Paint()..color = AppColors.sun);

    void nube(double x, double y, double k) {
      final p = Paint()..color = Colors.white.withValues(alpha: 0.20);
      final c = Offset(s.width * x, s.height * y);
      canvas.drawCircle(c, 10 * k, p);
      canvas.drawCircle(c + Offset(12 * k, 3 * k), 13 * k, p);
      canvas.drawCircle(c + Offset(27 * k, 4 * k), 9 * k, p);
    }

    nube(0.60, 0.22, 1);
    nube(0.40, 0.62, 0.8);

    Path colina(double base, double amp) => Path()
      ..moveTo(0, s.height)
      ..lineTo(0, s.height * base)
      ..cubicTo(s.width * 0.28, s.height * (base - amp), s.width * 0.58, s.height * (base + amp), s.width, s.height * (base - amp * 0.4))
      ..lineTo(s.width, s.height)
      ..close();

    canvas.drawPath(colina(0.78, 0.12), Paint()..color = AppColors.greenLight.withValues(alpha: 0.50));
    final frente = colina(0.90, 0.07);
    canvas.drawPath(frente, Paint()..color = AppColors.greenDeep.withValues(alpha: 0.55));

    // Surcos de cultivo sobre la colina del frente.
    canvas.save();
    canvas.clipPath(frente);
    final surco = Paint()
      ..color = Colors.white.withValues(alpha: 0.12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (var i = 1; i <= 3; i++) {
      final y = s.height * (0.90 + i * 0.035);
      canvas.drawPath(
        Path()
          ..moveTo(0, y)
          ..quadraticBezierTo(s.width * 0.5, y - s.height * 0.05, s.width, y - s.height * 0.015),
        surco,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Título de pantalla sobre el encabezado verde (texto blanco).
class TituloPantalla extends StatelessWidget {
  final String texto;
  final String? subtitulo;
  const TituloPantalla(this.texto, {super.key, this.subtitulo});

  @override
  Widget build(BuildContext context) {
    return EncabezadoMarca(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          width: double.infinity,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(
              header: true,
              child: Text(texto, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
            ),
            if (subtitulo != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(subtitulo!, style: const TextStyle(fontSize: 14.5, color: Color(0xE6FFFFFF))),
              ),
          ]),
        ),
      ),
    );
  }
}
