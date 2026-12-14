import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../core/indices.dart';
import '../core/theme.dart';
import '../data/api_client.dart';
import '../widgets/common.dart';
import '../widgets/salud_widgets.dart';

/// Reportes ambientales (permiso ver_reportes: administrador).
/// Solo se pueden elegir los períodos que los datos guardados cubren completos;
/// los demás aparecen deshabilitados con el motivo. Requiere conexión con Django.
class ReportesScreen extends StatefulWidget {
  const ReportesScreen({super.key});

  @override
  State<ReportesScreen> createState() => _ReportesScreenState();
}

class _ReportesScreenState extends State<ReportesScreen> {
  String _corral = 'todos';
  bool _incluirDemo = true;
  String? _periodo;
  Map<String, dynamic>? _disp;
  Map<String, dynamic>? _reporte;
  String? _error;
  bool _cargando = false;
  String _variable = 'ith';

  @override
  void initState() {
    super.initState();
    _cargarDisponibles();
  }

  String get _filtros => 'corral=$_corral&demo=${_incluirDemo ? 1 : 0}';

  Future<void> _cargarDisponibles() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final d = Map<String, dynamic>.from(
          await ApiClient.instance.get('/api/reportes/ambientales/disponibles/?$_filtros'));
      final periodos = (d['periodos'] as List).cast<Map>();
      final disponibles = periodos.where((p) => p['disponible'] == true).map((p) => p['id'] as String).toList();
      setState(() {
        _disp = d;
        _periodo = disponibles.contains(_periodo) ? _periodo : (disponibles.isEmpty ? null : disponibles.first);
        _reporte = null;
      });
      if (_periodo != null) await _cargarReporte();
    } on ApiException catch (e) {
      setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _cargarReporte() async {
    if (_periodo == null) return;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = Map<String, dynamic>.from(
          await ApiClient.instance.get('/api/reportes/ambientales/?periodo=$_periodo&$_filtros'));
      final claves = (r['variables'] as List).map((v) => v['clave'] as String).toList();
      setState(() {
        _reporte = r;
        if (!claves.contains(_variable) && claves.isNotEmpty) _variable = claves.first;
      });
    } on ApiException catch (e) {
      setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _copiarCsv() async {
    try {
      final csv = await ApiClient.instance
          .getTexto('/api/reportes/ambientales/?periodo=$_periodo&$_filtros&formato=csv');
      await Clipboard.setData(ClipboardData(text: csv));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Reporte copiado en formato CSV: pégalo en Excel, un correo o un documento.')));
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensaje)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _disp;
    return Scaffold(
      body: Column(children: [
        EncabezadoSub(
          'Reportes ambientales',
          subtitulo: 'Cómo estuvo el ambiente de los corrales',
          acciones: [
            if (_reporte != null) AccionEncabezado(icono: FontAwesomeIcons.copy, tooltip: 'Copiar CSV', onPressed: _copiarCsv),
            AccionEncabezado(icono: FontAwesomeIcons.arrowsRotate, tooltip: 'Actualizar', onPressed: _cargando ? null : _cargarDisponibles),
          ],
        ),
        Expanded(child: RefreshIndicator(
        onRefresh: _cargarDisponibles,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (d != null) _filtrosCard(d),
            if (_cargando) const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
            if (_error != null)
              AppCard(child: Text(_error!, style: const TextStyle(color: AppColors.red))),
            if (d != null && d['aviso'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('${d['aviso']}', style: const TextStyle(fontSize: 12, color: AppColors.orange)),
              ),
            if (d != null && _periodo == null && !_cargando)
              const AppCard(
                child: Text('Todavía no hay datos que cubran un día completo. '
                    'Los reportes se habilitan a medida que los sensores acumulan registros.'),
              ),
            if (_reporte != null) ..._contenidoReporte(_reporte!),
          ],
        ),
      )),
      ]),
    );
  }

  Widget _filtrosCard(Map<String, dynamic> d) {
    final corrales = (d['corrales_con_datos'] as List).cast<int>();
    final periodos = (d['periodos'] as List).cast<Map>();
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('Corral: ', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(width: 8),
          DropdownButton<String>(
            value: _corral,
            items: [
              const DropdownMenuItem(value: 'todos', child: Text('Todos')),
              for (final c in corrales) DropdownMenuItem(value: '$c', child: Text('Corral $c')),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() => _corral = v);
              _cargarDisponibles();
            },
          ),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final p in periodos)
            ChoiceChip(
              label: Text(_nombreCorto(p['id'] as String)),
              selected: _periodo == p['id'],
              onSelected: p['disponible'] == true
                  ? (_) {
                      setState(() => _periodo = p['id'] as String);
                      _cargarReporte();
                    }
                  : null,
            ),
        ]),
        for (final p in periodos.where((p) => p['disponible'] != true && (p['motivo'] as String).isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('${_nombreCorto(p['id'] as String)}: ${p['motivo']}',
                style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
          ),
        if (d['hay_demo'] == true)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Incluir histórico de demostración', style: TextStyle(fontSize: 13)),
            subtitle: const Text('Datos generados para presentar reportes largos; desactívalo para ver solo lo medido.',
                style: TextStyle(fontSize: 11)),
            value: _incluirDemo,
            onChanged: (v) {
              setState(() => _incluirDemo = v);
              _cargarDisponibles();
            },
          ),
      ]),
    );
  }

  static String _nombreCorto(String id) =>
      const {'dia': 'Día', 'semana': 'Semana', 'mes': 'Mes', 'anio': 'Año'}[id] ?? id;

  List<Widget> _contenidoReporte(Map<String, dynamic> r) {
    final variables = (r['variables'] as List).cast<Map>();
    final niveles = Map<String, dynamic>.from(r['niveles'] as Map);
    final hallazgos = (r['hallazgos'] as List).cast<Map>();
    final sel = variables.firstWhere((v) => v['clave'] == _variable, orElse: () => variables.first);
    final desde = DateTime.parse(r['desde'] as String);
    final hasta = DateTime.parse(r['hasta'] as String);
    final corrales = (r['corrales'] as List).join(', ');
    return [
      const SizedBox(height: 12),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${r['nombre']}', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.green)),
          Text('${_fecha(desde)} a ${_fecha(hasta)} · Corral(es) $corrales',
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [
            Pill('Cobertura ${r['cobertura_pct']} %', bg: AppColors.greenSoft, fg: AppColors.green),
            Pill('${_miles(r['lecturas'] as int)} lecturas', bg: AppColors.blueSoft, fg: AppColors.blue),
            if (r['incluye_demo'] == true)
              const Pill('Incluye histórico de demostración', bg: AppColors.orangeSoft, fg: Color(0xFF8A5A00)),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      _titulo('Tiempo en cada nivel de salud'),
      AppCard(child: _BarraNiveles(niveles)),
      if (hallazgos.isNotEmpty) ...[
        const SizedBox(height: 12),
        _titulo('Hallazgos'),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final h in hallazgos)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  FaIcon(FontAwesomeIcons.triangleExclamation, size: 16, color: colorNivel(_nivel(h['nivel'] as String))),
                  const SizedBox(width: 6),
                  Expanded(child: Text('${h['texto']}', style: const TextStyle(fontSize: 13))),
                ]),
              ),
          ]),
        ),
      ],
      const SizedBox(height: 12),
      _titulo('Evolución'),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DropdownButton<String>(
            isExpanded: true,
            value: sel['clave'] as String,
            items: [
              for (final v in variables)
                DropdownMenuItem(value: v['clave'] as String, child: Text('${v['nombre']}', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() => _variable = v ?? _variable),
          ),
          const SizedBox(height: 8),
          SizedBox(height: 190, child: _GraficoSerie(serie: (sel['serie'] as List).cast<Map>(), unidad: '${sel['unidad']}')),
          const SizedBox(height: 6),
          const Row(children: [
            _Leyenda(color: AppColors.green, texto: 'Promedio'),
            SizedBox(width: 12),
            _Leyenda(color: AppColors.greenSoft, texto: 'Rango mínimo–máximo'),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      _titulo('Resumen por variable'),
      AppCard(
        child: Table(
          columnWidths: const {0: FlexColumnWidth(2.4), 1: FlexColumnWidth(), 2: FlexColumnWidth(), 3: FlexColumnWidth()},
          children: [
            const TableRow(children: [
              _Celda('Variable', negrita: true),
              _Celda('Mín', negrita: true),
              _Celda('Prom', negrita: true),
              _Celda('Máx', negrita: true),
            ]),
            for (final v in variables)
              TableRow(children: [
                _Celda('${v['nombre']}${(v['unidad'] as String).isEmpty ? '' : ' (${v['unidad']})'}'),
                _Celda(_num(v['min'])),
                _Celda(_num(v['promedio'])),
                _Celda(_num(v['max'])),
              ]),
          ],
        ),
      ),
      const SizedBox(height: 24),
    ];
  }

  static NivelIndice _nivel(String n) => switch (n) {
        'PELIGRO' => NivelIndice.peligro,
        'RIESGO' => NivelIndice.riesgo,
        'ATENCION' => NivelIndice.atencion,
        _ => NivelIndice.optimo,
      };

  static Widget _titulo(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.text)),
      );

  static String _fecha(DateTime t) {
    final l = t.toLocal();
    String dos(int n) => n.toString().padLeft(2, '0');
    return '${dos(l.day)}-${dos(l.month)}-${l.year} ${dos(l.hour)}:${dos(l.minute)}';
  }

  static String _num(dynamic v) => (v as num).toStringAsFixed(1).replaceAll('.', ',');

  static String _miles(int n) =>
      n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
}

class _BarraNiveles extends StatelessWidget {
  final Map<String, dynamic> niveles;
  const _BarraNiveles(this.niveles);

  static const _orden = [
    ('OPTIMO', NivelIndice.optimo),
    ('ATENCION', NivelIndice.atencion),
    ('RIESGO', NivelIndice.riesgo),
    ('PELIGRO', NivelIndice.peligro),
  ];

  @override
  Widget build(BuildContext context) {
    double pct(String k) => ((niveles[k] as Map?)?['porcentaje'] as num?)?.toDouble() ?? 0;
    final total = _orden.fold<double>(0, (s, e) => s + pct(e.$1));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          height: 18,
          child: total == 0
              ? Container(color: AppColors.border)
              : Row(children: [
                  for (final (k, n) in _orden)
                    if (pct(k) > 0) Expanded(flex: (pct(k) * 10).round().clamp(1, 1000), child: Container(color: colorNivel(n))),
                ]),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 12, runSpacing: 4, children: [
        for (final (k, n) in _orden)
          _Leyenda(color: colorNivel(n), texto: '${textoNivel(n)} ${pct(k).toStringAsFixed(1).replaceAll('.', ',')} %'),
      ]),
      const SizedBox(height: 4),
      const Text('Según el índice más exigente de cada lectura.',
          style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
    ]);
  }
}

class _Leyenda extends StatelessWidget {
  final Color color;
  final String texto;
  const _Leyenda({required this.color, required this.texto});

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 4),
        Text(texto, style: const TextStyle(fontSize: 11)),
      ]);
}

class _Celda extends StatelessWidget {
  final String texto;
  final bool negrita;
  const _Celda(this.texto, {this.negrita = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Text(texto, style: TextStyle(fontSize: 12, fontWeight: negrita ? FontWeight.w700 : FontWeight.normal)),
      );
}

/// Gráfico simple sin dependencias: banda mínimo–máximo y línea del promedio.
class _GraficoSerie extends StatelessWidget {
  final List<Map> serie;
  final String unidad;
  const _GraficoSerie({required this.serie, required this.unidad});

  @override
  Widget build(BuildContext context) {
    if (serie.isEmpty) return const Center(child: Text('Sin datos para esta variable.'));
    return CustomPaint(painter: _PintorSerie(serie, unidad), size: Size.infinite);
  }
}

class _PintorSerie extends CustomPainter {
  final List<Map> serie;
  final String unidad;
  _PintorSerie(this.serie, this.unidad);

  @override
  void paint(Canvas canvas, Size size) {
    const izq = 38.0, abajo = 22.0, arriba = 6.0;
    final ancho = size.width - izq - 4, alto = size.height - abajo - arriba;
    final mins = serie.map((p) => (p['min'] as num).toDouble());
    final maxs = serie.map((p) => (p['max'] as num).toDouble());
    var lo = mins.reduce((a, b) => a < b ? a : b), hi = maxs.reduce((a, b) => a > b ? a : b);
    if (hi - lo < 1) {
      hi += 0.5;
      lo -= 0.5;
    }
    final margen = (hi - lo) * 0.08;
    lo -= margen;
    hi += margen;
    double x(int i) => izq + (serie.length == 1 ? ancho / 2 : ancho * i / (serie.length - 1));
    double y(double v) => arriba + alto * (1 - (v - lo) / (hi - lo));

    final guia = Paint()..color = AppColors.border..strokeWidth = 1;
    const estilo = TextStyle(fontSize: 9, color: AppColors.textMuted);
    for (var k = 0; k <= 3; k++) {
      final v = lo + (hi - lo) * k / 3;
      canvas.drawLine(Offset(izq, y(v)), Offset(size.width - 4, y(v)), guia);
      _texto(canvas, v.toStringAsFixed(hi - lo < 10 ? 1 : 0), Offset(0, y(v) - 6), estilo, izq - 4);
    }

    final banda = Path()..moveTo(x(0), y((serie[0]['max'] as num).toDouble()));
    for (var i = 1; i < serie.length; i++) {
      banda.lineTo(x(i), y((serie[i]['max'] as num).toDouble()));
    }
    for (var i = serie.length - 1; i >= 0; i--) {
      banda.lineTo(x(i), y((serie[i]['min'] as num).toDouble()));
    }
    banda.close();
    canvas.drawPath(banda, Paint()..color = AppColors.greenSoft);

    final linea = Path()..moveTo(x(0), y((serie[0]['promedio'] as num).toDouble()));
    for (var i = 1; i < serie.length; i++) {
      linea.lineTo(x(i), y((serie[i]['promedio'] as num).toDouble()));
    }
    canvas.drawPath(
        linea,
        Paint()
          ..color = AppColors.green
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke);

    final paso = (serie.length / 5).ceil().clamp(1, 1000);
    for (var i = 0; i < serie.length; i += paso) {
      _texto(canvas, '${serie[i]['etiqueta']}', Offset(x(i) - 22, size.height - abajo + 6), estilo, 60);
    }
  }

  void _texto(Canvas c, String t, Offset o, TextStyle s, double maxAncho) {
    final tp = TextPainter(text: TextSpan(text: t, style: s), textDirection: TextDirection.ltr, maxLines: 1)
      ..layout(maxWidth: maxAncho);
    tp.paint(c, o);
  }

  @override
  bool shouldRepaint(covariant _PintorSerie old) => old.serie != serie;
}
