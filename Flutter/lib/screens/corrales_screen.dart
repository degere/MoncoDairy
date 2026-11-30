import 'package:flutter/material.dart';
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
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      itemCount: corrales.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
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
      child: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            Text('Hola, $nombre', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white)),
            OnlineBadge(enLinea: enLinea, sobreOscuro: true),
          ],
        ),
        const SizedBox(height: 6),
        Semantics(
          header: true,
          child: const Text('Estado de tus corrales',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
        ),
        if (corrales != null) ...[
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: _Resumen(cuenta(Nivel.ok), 'Normales', Icons.check_circle, AppColors.greenLight)),
            const SizedBox(width: 8),
            Expanded(child: _Resumen(cuenta(Nivel.alerta), 'Atención', Icons.warning_amber_rounded, AppColors.orange)),
            const SizedBox(width: 8),
            Expanded(child: _Resumen(cuenta(Nivel.critico), 'Peligro', Icons.error, const Color(0xFFFF8A80))),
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
  final IconData icono;
  final Color color;
  const _Resumen(this.cantidad, this.etiqueta, this.icono, this.color);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$cantidad corrales $etiqueta',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icono, size: 20, color: color),
              const SizedBox(width: 6),
              Text('$cantidad', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
            ]),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(etiqueta, style: const TextStyle(fontSize: 13, color: Color(0xFFD7EAD8))),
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
            const Icon(Icons.cloud_off, size: 56, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text(mensaje, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
            const SizedBox(height: 16),
            OutlinedButton.icon(onPressed: onReintentar, icon: const Icon(Icons.refresh), label: const Text('Reintentar')),
          ],
        ),
      ),
    );
  }
}

class _CorralCard extends StatelessWidget {
  final Corral corral;
  const _CorralCard({required this.corral});

  @override
  Widget build(BuildContext context) {
    final nivel = corral.nivelHumedad;
    final estadoDatos = corral.enVivo ? 'En vivo' : (corral.antiguedadSegundos != null ? 'Sin datos recientes' : 'Datos simulados');
    return Semantics(
      button: true,
      label: '${corral.nombre}. Humedad ${corral.humedad.toStringAsFixed(0)} por ciento, ${nivelEtiqueta(nivel)}. '
          'Temperatura ${corral.temperatura.toStringAsFixed(0)} grados. $estadoDatos. Toca para ver el detalle.',
      child: ExcludeSemantics(
        child: AppCard(
          acento: nivelColor(nivel),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CorralDetailScreen(corral: corral))),
          child: Row(children: [
            GaugeCircular(valor: corral.humedad, color: nivelColor(nivel), texto: '${corral.humedad.toStringAsFixed(0)}%', tamano: 70),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(corral.nombre, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 4),
                Row(children: [
                  const Icon(Icons.thermostat, size: 18, color: AppColors.blue),
                  Text(' ${corral.temperatura.toStringAsFixed(0)}°C', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(width: 10),
                  Flexible(child: Text(estadoDatos, style: Theme.of(context).textTheme.bodySmall)),
                ]),
                const SizedBox(height: 6),
                NivelPill(nivel),
              ]),
            ),
            const Icon(Icons.chevron_right, size: 28, color: AppColors.textMuted),
          ]),
        ),
      ),
    );
  }
}
