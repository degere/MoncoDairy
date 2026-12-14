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
  final bool sol;
  final bool nubes;
  const EncabezadoMarca({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 22), this.sol = true, this.nubes = true});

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
          painter: _PaisajePainter(sol: sol, nubes: nubes),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Sol, nubes y dos colinas con surcos de cultivo. Todo con transparencias para no pelear con el texto.
class _PaisajePainter extends CustomPainter {
  final bool sol;
  final bool nubes;
  const _PaisajePainter({this.sol = true, this.nubes = true});

  @override
  void paint(Canvas canvas, Size s) {
    if (sol) {
      final centro = Offset(s.width * 0.86, s.height * 0.30);
      canvas.drawCircle(centro, 46, Paint()..color = AppColors.sun.withValues(alpha: 0.20));
      canvas.drawCircle(centro, 30, Paint()..color = AppColors.sun);
    }

    void nube(double x, double y, double k) {
      final p = Paint()..color = Colors.white.withValues(alpha: 0.20);
      final c = Offset(s.width * x, s.height * y);
      canvas.drawCircle(c, 10 * k, p);
      canvas.drawCircle(c + Offset(12 * k, 3 * k), 13 * k, p);
      canvas.drawCircle(c + Offset(27 * k, 4 * k), 9 * k, p);
    }

    if (nubes) {
      nube(0.60, 0.22, 1);
      nube(0.40, 0.62, 0.8);
    }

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
  bool shouldRepaint(covariant _PaisajePainter old) => old.sol != sol || old.nubes != nubes;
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

/// Encabezado de una pantalla secundaria (se abre desde Ajustes): flecha para volver, título y acciones, sobre el verde de campo.
class EncabezadoSub extends StatelessWidget {
  final String titulo;
  final String? subtitulo;
  final List<Widget> acciones;
  const EncabezadoSub(this.titulo, {super.key, this.subtitulo, this.acciones = const []});

  @override
  Widget build(BuildContext context) {
    return EncabezadoMarca(
      sol: acciones.isEmpty,
      nubes: false,
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 26),
      child: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            IconButton(
              tooltip: 'Volver',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const FaIcon(FontAwesomeIcons.arrowLeft, color: Colors.white, size: 24),
            ),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(titulo, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
              ),
            ),
            ...acciones,
          ]),
          if (subtitulo != null)
            Padding(
              padding: const EdgeInsets.only(left: 14, right: 12, top: 2),
              child: Text(subtitulo!, style: const TextStyle(fontSize: 14, color: Color(0xE6FFFFFF))),
            ),
        ]),
      ),
    );
  }
}

/// Botón de icono blanco para las acciones de [EncabezadoSub].
class AccionEncabezado extends StatelessWidget {
  final FaIconData icono;
  final String tooltip;
  final VoidCallback? onPressed;
  const AccionEncabezado({super.key, required this.icono, required this.tooltip, this.onPressed});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: FaIcon(icono, color: onPressed == null ? const Color(0x80FFFFFF) : Colors.white, size: 22),
      );
}

/// Cuadro de color con un icono blanco dentro (mismo recurso que las tarjetas de avisos y sensores).
class IconoCuadro extends StatelessWidget {
  final FaIconData icono;
  final Color color;
  final double tamano;
  const IconoCuadro(this.icono, {super.key, this.color = AppColors.green, this.tamano = 46});

  @override
  Widget build(BuildContext context) => Container(
        width: tamano,
        height: tamano,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(tamano * 0.3)),
        child: FaIcon(icono, size: tamano * 0.42, color: Colors.white),
      );
}

/// Título de sección dentro de una lista (por ejemplo en Ajustes).
class SeccionTitulo extends StatelessWidget {
  final String texto;
  const SeccionTitulo(this.texto, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: Text(texto, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.text)),
      );
}

/// Fila de menú: cuadro de color, título, descripción y flecha.
class TarjetaMenu extends StatelessWidget {
  final FaIconData icono;
  final Color color;
  final String titulo;
  final String descripcion;
  final VoidCallback onTap;
  const TarjetaMenu({super.key, required this.icono, required this.titulo, required this.descripcion, required this.onTap, this.color = AppColors.green});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$titulo. $descripcion',
      child: ExcludeSemantics(
        child: AppCard(
          onTap: onTap,
          child: Row(children: [
            IconoCuadro(icono, color: color),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(titulo, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: AppColors.text)),
                const SizedBox(height: 2),
                Text(descripcion, style: const TextStyle(fontSize: 13.5, color: AppColors.textMuted)),
              ]),
            ),
            const FaIcon(FontAwesomeIcons.chevronRight, size: 16, color: AppColors.textMuted),
          ]),
        ),
      ),
    );
  }
}