import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/auth_service.dart';
import '../core/indices.dart';
import '../core/theme.dart';
import '../data/repository.dart';
import '../data/sync_service.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/salud_widgets.dart';
import 'corral_detail_screen.dart';

/// Estado único del corral: el peor entre los índices de salud y la humedad.
NivelIndice estadoCorral(Corral c) {
  final deHumedad = switch (c.nivelHumedad) {
    Nivel.critico => NivelIndice.riesgo,
    Nivel.alerta => NivelIndice.atencion,
    Nivel.ok => NivelIndice.optimo,
  };
  final deIndices = nivelMaximo(c.indices);
  return deIndices.index >= deHumedad.index ? deIndices : deHumedad;
}

/// Los 4 niveles de los índices en los 3 colores de las tarjetas (Riesgo y Peligro van en rojo).
Nivel nivelTarjeta(NivelIndice n) => switch (n) {
      NivelIndice.optimo => Nivel.ok,
      NivelIndice.atencion => Nivel.alerta,
      _ => Nivel.critico,
    };

class CorralesScreen extends StatefulWidget {
  final String usuario;
  const CorralesScreen({super.key, required this.usuario});

  @override
  State<CorralesScreen> createState() => _CorralesScreenState();
}

class _CorralesScreenState extends State<CorralesScreen> {
  // La lectura local se crea una vez por versión de datos (no en cada build: eso
  // reiniciaba la carga sin fin cuando algo redibujaba la pantalla).
  int _version = -1;
  Future<List<Corral>>? _futuro;

  Future<List<Corral>> _corrales(int version) {
    if (version != _version || _futuro == null) {
      _version = version;
      _futuro = Repository.instance.getCorrales();
    }
    return _futuro!;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: SyncService.instance.datosVersion,
      builder: (_, version, __) => FutureBuilder<List<Corral>>(
        future: _corrales(version),
        builder: (context, snap) {
          // RBAC: el corral de partos solo con ver_maternidad.
          final auth = AuthService.instance;
          final corrales = snap.data == null
              ? null
              : [
                  for (final c in snap.data!)
                    if (!c.esMaternidad || auth.puede('ver_maternidad')) c,
                ];
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Encabezado(usuario: widget.usuario, corrales: corrales),
            Expanded(child: _cuerpo(snap, corrales)),
          ]);
        },
      ),
    );
  }

  Widget _cuerpo(AsyncSnapshot<List<Corral>> snap, List<Corral>? corrales) {
    if (snap.hasError) {
      debugPrint('[CORRALES] ${snap.error}\n${snap.stackTrace}');
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const FaIcon(FontAwesomeIcons.plugCircleXmark, size: 56, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text('No se pudieron leer los corrales guardados:\n${snap.error}',
                textAlign: TextAlign.center, style: const TextStyle(color: AppColors.red)),
          ]),
        ),
      );
    }
    if (corrales == null) return const Center(child: CircularProgressIndicator());
    if (corrales.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            IconoCuadro(FontAwesomeIcons.seedling, tamano: 72),
            SizedBox(height: 18),
            Text('Todavía no hay corrales reportando',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.text)),
            SizedBox(height: 8),
            Text('Cuando un nodo envíe su primera lectura, el corral aparecerá aquí.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
          ]),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: SyncService.instance.sincronizarAhora,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
        itemCount: corrales.length,
        separatorBuilder: (_, __) => const SizedBox(height: 14),
        itemBuilder: (_, i) => _CorralCard(corral: corrales[i]),
      ),
    );
  }
}

class _Encabezado extends StatelessWidget {
  final String usuario;
  final List<Corral>? corrales;
  const _Encabezado({required this.usuario, required this.corrales});

  @override
  Widget build(BuildContext context) {
    final lista = corrales ?? const <Corral>[];
    int cuenta(Nivel n) => lista.where((c) => nivelTarjeta(estadoCorral(c)) == n).length;
    final nombre = usuario.contains('@') ? usuario.split('@').first : usuario;
    return EncabezadoMarca(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            ValueListenableBuilder<SesionUsuario?>(
              valueListenable: AuthService.instance.sesion,
              builder: (_, s, __) => Text(
                s == null ? 'Hola, $nombre' : 'Hola, $nombre · ${s.rolLegible}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Color(0xE6FFFFFF)),
              ),
            ),
            // Conexión real con Django (no un texto fijo).
            ValueListenableBuilder<EstadoSync>(
              valueListenable: SyncService.instance.estado,
              builder: (_, e, __) => OnlineBadge(
                enLinea: e.conexion == Conexion.enLinea,
                texto: switch (e.conexion) {
                  Conexion.enLinea => e.sincronizando ? 'Sincronizando' : 'En línea',
                  Conexion.sinConexion => 'Sin conexión',
                  Conexion.desconocida => 'Conectando…',
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Semantics(
          header: true,
          child: const Text('Estado de tus corrales',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: Colors.white)),
        ),
        if (corrales != null && corrales!.isNotEmpty) ...[
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: _Resumen(cuenta(Nivel.ok), 'Normales', Nivel.ok)),
            const SizedBox(width: 10),
            Expanded(child: _Resumen(cuenta(Nivel.alerta), 'Atención', Nivel.alerta)),
            const SizedBox(width: 10),
            Expanded(child: _Resumen(cuenta(Nivel.critico), 'Riesgo', Nivel.critico)),
          ]),
        ],
      ]),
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
              Text('$cantidad',
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: AppColors.text, height: 1.1)),
            ]),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(etiqueta,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textMuted)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Tarjeta sólida de color según el estado del corral (verde pasto / amarillo sol / rojo tierra).
class _CorralCard extends StatelessWidget {
  final Corral corral;
  const _CorralCard({required this.corral});

  @override
  Widget build(BuildContext context) {
    final estado = estadoCorral(corral);
    final nivel = nivelTarjeta(estado);
    final fondo = nivelCardColor(nivel);
    final sobre = nivelCardTexto(nivel);
    final estadoDatos = corral.enVivo ? 'En vivo · ${haceCuanto(corral.actualizado)}' : 'Datos simulados';
    final temp = corral.temperatura;
    final hum = corral.humedad;
    const radio = BorderRadius.all(Radius.circular(26));
    return Semantics(
      button: true,
      label: '${corral.nombre}. ${textoNivel(estado)}. '
          'Temperatura ${temp == null ? 'sin dato' : '${temp.toStringAsFixed(1)} grados'}. '
          'Humedad ${hum == null ? 'sin dato' : '${hum.toStringAsFixed(0)} por ciento'}. $estadoDatos. Toca para ver el detalle.',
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
                        Row(children: [
                          Flexible(
                            child: Text(corral.nombre,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: sobre)),
                          ),
                          if (corral.enVivo) ...[
                            const SizedBox(width: 6),
                            FaIcon(FontAwesomeIcons.towerBroadcast, size: 14, color: sobre),
                          ],
                        ]),
                        const SizedBox(height: 2),
                        Text(temp == null ? '—' : '${temp.toStringAsFixed(1)}°C',
                            style: kEstiloCifra.copyWith(color: sobre, fontSize: 38)),
                        const SizedBox(height: 8),
                        Row(children: [
                          Flexible(
                            child: Pill(textoNivel(estado), bg: Colors.white, fg: nivelTexto(nivel), icon: nivelIcono(nivel)),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(estadoDatos,
                                maxLines: 2,
                                style: TextStyle(fontSize: 13.5, color: sobre.withValues(alpha: 0.9))),
                          ),
                        ]),
                      ]),
                    ),
                    const SizedBox(width: 12),
                    Column(mainAxisSize: MainAxisSize.min, children: [
                      GaugeCircular(
                        valor: hum ?? 0,
                        color: sobre,
                        trackColor: sobre.withValues(alpha: 0.25),
                        textColor: sobre,
                        texto: hum == null ? '—' : '${hum.toStringAsFixed(0)}%',
                        tamano: 80,
                      ),
                      const SizedBox(height: 4),
                      Text('Humedad',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: sobre.withValues(alpha: 0.9))),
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
