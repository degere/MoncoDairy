import 'dart:math' as math;

/// Catálogo de variables e índices de salud para terneros.
///
/// Espejo de django/sensores/indices.py: los índices se calculan en el teléfono,
/// así funcionan sin conexión. Si cambias un umbral aquí, cámbialo también en Django.
/// Las fuentes de cada umbral están documentadas en ese archivo de Django.
///
/// Cada índice declara qué variables necesita; solo se calcula (y se muestra) cuando
/// la lectura trae todas esas variables, es decir, cuando ese sensor está activo.

class VariableSensor {
  final String clave;
  final String nombre;
  final String unidad;
  const VariableSensor(this.clave, this.nombre, this.unidad);
}

const variablesSensor = <String, VariableSensor>{
  'temperatura_c':
      VariableSensor('temperatura_c', 'Temperatura del aire', '°C'),
  'humedad_pct': VariableSensor('humedad_pct', 'Humedad relativa', '%'),
  'luz_pct': VariableSensor('luz_pct', 'Luz (relativa)', '%'),
  'ruido_db': VariableSensor('ruido_db', 'Ruido', 'dB'),
  'nh3_ppm': VariableSensor('nh3_ppm', 'Amoníaco (NH3)', 'ppm'),
  'co2_ppm': VariableSensor('co2_ppm', 'Dióxido de carbono (CO2)', 'ppm'),
  'viento_ms': VariableSensor('viento_ms', 'Velocidad del aire', 'm/s'),
  'humedad_cama_pct': VariableSensor('humedad_cama_pct', 'Humedad de la cama (paja)', '%'),
  'temperatura_cama_c': VariableSensor('temperatura_cama_c', 'Temperatura de la cama', '°C'),
  'humedad_suelo_pct': VariableSensor('humedad_suelo_pct', 'Humedad del suelo del corral (sensor de agua)', '%'),
};

enum NivelIndice { optimo, atencion, riesgo, peligro }

class ResultadoIndice {
  final String id;
  final String nombre;
  final double valor;
  final String unidad;
  final NivelIndice nivel;
  final String mensaje;
  final String recomendacion;
  final String fuente;
  final List<String> factores;

  const ResultadoIndice({
    required this.id,
    required this.nombre,
    required this.valor,
    required this.unidad,
    required this.nivel,
    required this.mensaje,
    this.recomendacion = '',
    required this.fuente,
    this.factores = const [],
  });
}

class IndicePendiente {
  final String id;
  final String nombre;
  final List<String> faltan;
  const IndicePendiente(this.id, this.nombre, this.faltan);
}

const edadDiasPorDefecto = 14; // ternerera de neonatos (< 3 semanas)
const tempCriticaSuperior = 26.0;

/// Límites de Atterberg del suelo del corral, en % de agua sobre masa seca (ASTM D4318).
/// VALORES PROVISORIOS (arcilla de baja plasticidad típica): reemplazar por el ensayo de
/// laboratorio del suelo real. Espejo de LIMITE_LIQUIDO_PCT / LIMITE_PLASTICO_PCT en Django.
const limiteLiquidoPct = 40.0;
const limitePlasticoPct = 20.0;
// ------------------------------------------------------------------ fórmulas
/// ITH, ecuación NRC (1971).
double calcularIth(double t, double hr) =>
    (1.8 * t + 32) - (0.55 - 0.0055 * hr) * (1.8 * t - 26);

/// Punto de rocío (Magnus, a=17,62, b=243,12 °C).
double puntoDeRocio(double t, double hr) {
  const a = 17.62, b = 243.12;
  final g = math.log(math.max(hr, 1.0) / 100.0) + a * t / (b + t);
  return b * g / (a - g);
}

/// Temperatura crítica inferior: NRC sin medición de aire; tabla AHDB interpolada con aire.
double temperaturaCriticaInferior(int edadDias, [double? viento]) {
  if (viento == null) return edadDias < 21 ? 15.0 : 10.0;
  final fEdad = (edadDias / 30.0).clamp(0.0, 1.0);
  final fAire = ((viento - 0.2) / 1.8).clamp(0.0, 1.0);
  final quieto = 9.0 - 9.0 * fEdad;
  final corriente = 17.0 - 8.0 * fEdad;
  return quieto + (corriente - quieto) * fAire;
}

// ------------------------------------------------------------------- índices
ResultadoIndice _ith(Map<String, double> m, int edad, int? hora) {
  final v = calcularIth(m['temperatura_c']!, m['humedad_pct']!);
  final (nivel, msg, rec) = v >= 78
      ? (
          NivelIndice.peligro,
          'Estrés por calor en terneros (ITH ≥ 78).',
          'Sombra, ventilación forzada y agua fresca a libre disposición.'
        )
      : v >= 72
          ? (
              NivelIndice.riesgo,
              'Los terneros muestran estrés por calor (ITH ≥ 72).',
              'Aumentar ventilación, asegurar agua y evitar manejo en horas de calor.'
            )
          : v >= 69
              ? (
                  NivelIndice.atencion,
                  'Empiezan a subir la respiración y la temperatura rectal (ITH ≥ 69).',
                  'Vigilar frecuencia respiratoria y consumo de leche.'
                )
              : (NivelIndice.optimo, 'Sin estrés por calor.', '');
  return ResultadoIndice(
    id: 'ith',
    nombre: 'Índice de temperatura y humedad (ITH/THI)',
    valor: v,
    unidad: '',
    nivel: nivel,
    mensaje: msg,
    recomendacion: rec,
    fuente: 'NRC 1971; Dado-Senn et al. 2023; AHDB; Kovács et al.',
  );
}

ResultadoIndice _confortTermico(Map<String, double> m, int edad, int? hora) {
  final t = m['temperatura_c']!;
  final tci = temperaturaCriticaInferior(edad, m['viento_ms']);
  NivelIndice nivel;
  String msg;
  var rec = '';
  if (t < tci) {
    final deficit = tci - t;
    nivel = deficit <= 5
        ? NivelIndice.atencion
        : (deficit <= 15 ? NivelIndice.riesgo : NivelIndice.peligro);
    msg =
        'Estrés por frío: ${deficit.toStringAsFixed(1)} °C bajo la temperatura crítica inferior '
        '(${tci.toStringAsFixed(1)} °C).';
    rec =
        'Cama profunda y seca, evitar corrientes de aire, chaqueta en terneros < 3 semanas.';
    if (edad < 21 && t < 15) {
      final gramos = ((15 - t) / 5).ceil() * 50;
      rec +=
          ' Sumar ~$gramos g/día de sustituto lácteo (+50 g por cada 5 °C bajo 15 °C).';
    }
  } else if (t > tempCriticaSuperior) {
    nivel = t < 32 ? NivelIndice.riesgo : NivelIndice.peligro;
    msg =
        'Sobre la temperatura crítica superior (${tempCriticaSuperior.toStringAsFixed(0)} °C).';
    rec = 'Sombra, ventilación y agua fresca.';
  } else {
    nivel = NivelIndice.optimo;
    msg =
        'Dentro de la zona termoneutral (${tci.toStringAsFixed(1)}–${tempCriticaSuperior.toStringAsFixed(0)} °C).';
  }
  return ResultadoIndice(
    id: 'confort_termico',
    nombre: 'Confort térmico (zona termoneutral)',
    valor: t,
    unidad: '°C',
    nivel: nivel,
    mensaje: msg,
    recomendacion: rec,
    fuente: 'NRC (Penn State Extension); AHDB; Neves et al. 2025',
  );
}

ResultadoIndice _riesgoPatogenos(Map<String, double> m, int edad, int? hora) {
  final t = m['temperatura_c']!, hr = m['humedad_pct']!;
  var puntos = 0;
  final factores = <String>[];
  if (hr >= 80) {
    puntos += 35;
    factores.add(
        'Humedad ${hr.toStringAsFixed(0)} % (≥ 80 %): más supervivencia de aerosoles');
  } else if (hr >= 70) {
    puntos += 15;
    factores.add('Humedad ${hr.toStringAsFixed(0)} % (70–80 %)');
  }
  final rocio = puntoDeRocio(t, hr);
  if (t - rocio < 2) {
    puntos += 25;
    factores.add(
        'Aire cerca de saturar (rocío ${rocio.toStringAsFixed(1)} °C): condensación y camas húmedas');
  }
  if (t < temperaturaCriticaInferior(edad, m['viento_ms'])) {
    puntos += 15;
    factores.add('Estrés por frío: menos energía para el sistema inmune');
  }
  final nh3 = m['nh3_ppm'];
  if (nh3 != null) {
    if (nh3 >= 10) {
      puntos += 25;
      factores.add(
          'Amoníaco ${nh3.toStringAsFixed(0)} ppm (≥ 10): irrita las vías respiratorias');
    } else if (nh3 >= 5) {
      puntos += 10;
      factores.add('Amoníaco ${nh3.toStringAsFixed(0)} ppm (5–10)');
    }
  }
  final co2 = m['co2_ppm'];
  if (co2 != null) {
    if (co2 >= 3000) {
      puntos += 15;
      factores.add(
          'CO2 ${co2.toStringAsFixed(0)} ppm: ventilación muy insuficiente');
    } else if (co2 >= 1540) {
      puntos += 8;
      factores
          .add('CO2 ${co2.toStringAsFixed(0)} ppm: ventilación insuficiente');
    }
  }
  puntos = math.min(puntos, 100);
  final (nivel, msg) = puntos >= 75
      ? (
          NivelIndice.peligro,
          'Ambiente muy favorable a patógenos respiratorios.'
        )
      : puntos >= 50
          ? (
              NivelIndice.riesgo,
              'Ambiente favorable a patógenos respiratorios.'
            )
          : puntos >= 25
              ? (
                  NivelIndice.atencion,
                  'Algunas condiciones favorecen patógenos.'
                )
              : (NivelIndice.optimo, 'Riesgo ambiental bajo.');
  return ResultadoIndice(
    id: 'riesgo_patogenos',
    nombre: 'Riesgo ambiental de patógenos',
    valor: puntos.toDouble(),
    unidad: '/100',
    nivel: nivel,
    mensaje: msg,
    recomendacion: puntos >= 25
        ? 'Mejorar ventilación sin corrientes, drenaje y recambio de cama.'
        : '',
    fuente:
        'DAERA; Teagasc 2025; UW–Madison (indicador heurístico del proyecto)',
    factores: factores,
  );
}

ResultadoIndice _amoniaco(Map<String, double> m, int edad, int? hora) {
  final v = m['nh3_ppm']!;
  final (nivel, msg) = v >= 25
      ? (
          NivelIndice.peligro,
          'Sobre el límite de exposición para personas (25 ppm).'
        )
      : v >= 10
          ? (
              NivelIndice.riesgo,
              'Sobre 10 ppm: asociado a enfermedad respiratoria bovina.'
            )
          : v >= 5
              ? (
                  NivelIndice.atencion,
                  'Aceptable, pero lo ideal es bajo 5 ppm.'
                )
              : (NivelIndice.optimo, 'Nivel recomendado (< 5 ppm).');
  return ResultadoIndice(
    id: 'amoniaco',
    nombre: 'Calidad del aire: amoníaco',
    valor: v,
    unidad: 'ppm',
    nivel: nivel,
    mensaje: msg,
    recomendacion:
        v >= 5 ? 'Retirar cama sucia (orina) y aumentar ventilación.' : '',
    fuente: 'UW–Madison Extension 2025; NIOSH',
  );
}

ResultadoIndice _co2(Map<String, double> m, int edad, int? hora) {
  final v = m['co2_ppm']!;
  final (nivel, msg) = v >= 3000
      ? (NivelIndice.peligro, 'Sobre 3000 ppm: ventilación muy insuficiente.')
      : v >= 1540
          ? (
              NivelIndice.atencion,
              'Sobre 1540 ppm: mejorar la renovación de aire.'
            )
          : (NivelIndice.optimo, 'Renovación de aire adecuada.');
  return ResultadoIndice(
    id: 'co2',
    nombre: 'Calidad del aire: CO2 (ventilación)',
    valor: v,
    unidad: 'ppm',
    nivel: nivel,
    mensaje: msg,
    recomendacion: v >= 1540
        ? 'Abrir entradas de aire o aumentar el caudal de ventilación.'
        : '',
    fuente:
        'Recomendación industrial 1540 ppm; legislación finlandesa 3000 ppm',
  );
}

ResultadoIndice _acustico(Map<String, double> m, int edad, int? hora) {
  final v = m['ruido_db']!;
  final (nivel, msg) = v >= 85
      ? (
          NivelIndice.peligro,
          'Ruido sobre 85 dB: no debe superarse en alojamientos.'
        )
      : v > 70
          ? (
              NivelIndice.atencion,
              'Ruido sobre 70 dB: nivel problemático en granjas.'
            )
          : (NivelIndice.optimo, 'Ruido adecuado (≤ 70 dB).');
  return ResultadoIndice(
    id: 'confort_acustico',
    nombre: 'Confort acústico',
    valor: v,
    unidad: 'dB',
    nivel: nivel,
    mensaje: msg,
    recomendacion: v > 70
        ? 'Revisar ventiladores y maquinaria; evitar ruidos bruscos.'
        : '',
    fuente: 'Animals 2023; Dimov et al. 2023 (Acoustics)',
  );
}

ResultadoIndice _iluminacion(Map<String, double> m, int edad, int? hora) {
  final v = m['luz_pct']!;
  final oscuroDeDia = hora != null && hora >= 9 && hora < 17 && v < 10;
  return ResultadoIndice(
    id: 'iluminacion',
    nombre: 'Iluminación',
    valor: v,
    unidad: '%',
    nivel: oscuroDeDia ? NivelIndice.atencion : NivelIndice.optimo,
    mensaje: oscuroDeDia
        ? 'Casi sin luz en horario diurno (9–17 h).'
        : 'Iluminación adecuada para la hora.',
    recomendacion: oscuroDeDia
        ? 'Encender iluminación: los terneros no deben estar en oscuridad de día.'
        : '',
    fuente: 'Directiva 2008/119/CE, anexo I',
  );
}

/// HU-002 camas calientes: humedad medida en la paja (no la del aire).
ResultadoIndice _estadoCama(Map<String, double> m, int edad, int? hora) {
  final v = m['humedad_cama_pct']!;
  final (nivel, msg, rec) = v >= 75
      ? (NivelIndice.riesgo, 'Cama mojada: favorece diarreas, neumonías y pérdida de calor del ternero.',
          'Recambio de paja ahora.')
      : v > 60
          ? (NivelIndice.atencion, 'Cama húmeda: sobre el límite seguro del 60 %.',
              'Agregar paja seca y revisar drenaje y bebederos.')
          : (NivelIndice.optimo, 'Cama seca.', '');
  return ResultadoIndice(
    id: 'estado_cama', nombre: 'Estado de la cama (camas calientes)', valor: v, unidad: '%',
    nivel: nivel, mensaje: msg, recomendacion: rec,
    fuente: 'Umbrales del diseño del proyecto (HU-002): seguro ≤ 60 %, crítico ≥ 75 %',
  );
}

/// Índice de barro: índice de liquidez de Atterberg, IL = (w − LP) / (LL − LP), con w la
/// humedad del suelo que entrega el sensor de agua (humedad_suelo_pct, % sobre masa seca).
/// IL < 0: suelo semisólido; 0–1: plástico (barro); ≥ 1: sobre el límite líquido (lodo fluido).
ResultadoIndice _barro(Map<String, double> m, int edad, int? hora) {
  final w = m['humedad_suelo_pct']!;
  const ip = limiteLiquidoPct - limitePlasticoPct;
  final il = (w - limitePlasticoPct) / ip;
  final (nivel, msg, rec) = il >= 1.0
      ? (
          NivelIndice.peligro,
          'Barro líquido: la humedad del suelo supera el límite líquido (${limiteLiquidoPct.toStringAsFixed(0)} %).',
          'Sacar a los terneros de la zona, drenar y reponer material firme (grava o paja seca).'
        )
      : il >= 0.5
          ? (
              NivelIndice.riesgo,
              'Barro: el suelo está muy blando (índice de liquidez ≥ 0,5).',
              'Drenar el corral y cubrir con cama seca o material firme.'
            )
          : il >= 0.25
              ? (
                  NivelIndice.atencion,
                  'Suelo blando: empieza a formarse barro (índice de liquidez ≥ 0,25).',
                  'Revisar drenaje y bebederos; agregar cama seca en la zona húmeda.'
                )
              : (NivelIndice.optimo, 'Suelo firme.', '');
  return ResultadoIndice(
    id: 'barro',
    nombre: 'Índice de barro (límites de Atterberg)',
    valor: il,
    unidad: '',
    nivel: nivel,
    mensaje: msg,
    recomendacion: rec,
    fuente: 'Atterberg (1911); ASTM D4318. Cortes 0,25 / 0,5 / 1,0: decisión del proyecto',
    factores: [
      'Humedad del suelo ${w.toStringAsFixed(1)} %',
      'Límite plástico ${limitePlasticoPct.toStringAsFixed(0)} % · límite líquido ${limiteLiquidoPct.toStringAsFixed(0)} % · IP ${ip.toStringAsFixed(0)}',
    ],
  );
}

typedef _FnIndice = ResultadoIndice Function(
    Map<String, double>, int edadDias, int? horaLocal);

class _DefIndice {
  final String id, nombre;
  final List<String> requiere;
  final _FnIndice fn;
  const _DefIndice(this.id, this.nombre, this.requiere, this.fn);
}

const _indices = <_DefIndice>[
  _DefIndice('ith', 'Índice de temperatura y humedad (ITH/THI)',
      ['temperatura_c', 'humedad_pct'], _ith),
  _DefIndice('confort_termico', 'Confort térmico (zona termoneutral)',
      ['temperatura_c'], _confortTermico),
  _DefIndice('riesgo_patogenos', 'Riesgo ambiental de patógenos',
      ['temperatura_c', 'humedad_pct'], _riesgoPatogenos),
  _DefIndice('amoniaco', 'Calidad del aire: amoníaco', ['nh3_ppm'], _amoniaco),
  _DefIndice('co2', 'Calidad del aire: CO2 (ventilación)', ['co2_ppm'], _co2),
  _DefIndice('confort_acustico', 'Confort acústico', ['ruido_db'], _acustico),
  _DefIndice('iluminacion', 'Iluminación', ['luz_pct'], _iluminacion),
  _DefIndice('estado_cama', 'Estado de la cama (camas calientes)', ['humedad_cama_pct'], _estadoCama),
  _DefIndice('barro', 'Índice de barro (límites de Atterberg)', ['humedad_suelo_pct'], _barro),
];

/// Solo los índices cuyos sensores están presentes.
List<ResultadoIndice> calcularIndices(Map<String, double> mediciones,
    {int edadDias = edadDiasPorDefecto, int? horaLocal}) {
  return [
    for (final d in _indices)
      if (d.requiere.every(mediciones.containsKey))
        d.fn(mediciones, edadDias, horaLocal),
  ];
}

/// Índices que se activarían agregando sensores.
List<IndicePendiente> indicesPendientes(Map<String, double> mediciones) {
  return [
    for (final d in _indices)
      if (!d.requiere.every(mediciones.containsKey))
        IndicePendiente(d.id, d.nombre,
            d.requiere.where((v) => !mediciones.containsKey(v)).toList()),
  ];
}

NivelIndice nivelMaximo(List<ResultadoIndice> indices) => indices.fold(
    NivelIndice.optimo, (a, i) => i.nivel.index > a.index ? i.nivel : a);
