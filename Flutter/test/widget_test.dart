// Pruebas de los índices de salud (mismos valores que django/sensores/tests.py,
// para comprobar que el cálculo en el teléfono coincide con el del servidor).
import 'package:flutter_test/flutter_test.dart';
import 'package:moncodairy_sense/core/indices.dart';
import 'package:moncodairy_sense/data/local_db.dart';

Map<String, NivelIndice> niveles(Map<String, double> m, {int edad = 14, int? hora}) =>
    {for (final i in calcularIndices(m, edadDias: edad, horaLocal: hora)) i.id: i.nivel};

void main() {
  test('ITH con la ecuación NRC y sus niveles', () {
    expect(calcularIth(25, 60), closeTo(72.82, 0.01));
    expect(calcularIth(20, 50), closeTo(65.25, 0.01));
    expect(niveles({'temperatura_c': 25, 'humedad_pct': 60})['ith'], NivelIndice.riesgo);
    expect(niveles({'temperatura_c': 20, 'humedad_pct': 50})['ith'], NivelIndice.optimo);
  });

  test('los índices se activan solo con los sensores necesarios', () {
    expect(niveles({'temperatura_c': 18}).keys.toSet(), {'confort_termico'});
    expect(niveles({'temperatura_c': 18, 'humedad_pct': 60}).keys.toSet(),
        {'ith', 'confort_termico', 'riesgo_patogenos'});
    expect(niveles({'nh3_ppm': 12, 'ruido_db': 90, 'co2_ppm': 900}).keys.toSet(),
        {'amoniaco', 'confort_acustico', 'co2'});
    final pend = {for (final p in indicesPendientes({'temperatura_c': 18})) p.id: p.faltan};
    expect(pend['ith'], ['humedad_pct']);
    expect(pend['amoniaco'], ['nh3_ppm']);
  });

  test('confort térmico según edad y velocidad del aire', () {
    expect(temperaturaCriticaInferior(10), 15.0);
    expect(temperaturaCriticaInferior(40), 10.0);
    expect(temperaturaCriticaInferior(0, 0.2), closeTo(9.0, 1e-9));
    expect(temperaturaCriticaInferior(0, 2.0), closeTo(17.0, 1e-9));
    final r = calcularIndices({'temperatura_c': 8.0}).single;
    expect(r.nivel, NivelIndice.riesgo);
    expect(r.recomendacion, contains('100 g'));
  });

  test('riesgo de patógenos con frío y aire saturado', () {
    final r = calcularIndices({'temperatura_c': 10.0, 'humedad_pct': 95.0}).firstWhere((i) => i.id == 'riesgo_patogenos');
    expect(r.valor, 75);
    expect(r.nivel, NivelIndice.peligro);
  });

  test('iluminación: oscuridad en horario diurno', () {
    expect(niveles({'luz_pct': 3}, hora: 11)['iluminacion'], NivelIndice.atencion);
    expect(niveles({'luz_pct': 3}, hora: 22)['iluminacion'], NivelIndice.optimo);
  });

  test('lectura de la API con sensores variables', () {
    final l = LecturaLocal.desdeApi({
      'id': '1764770000_WEMOS-D1-01',
      'corral_id': 1,
      'dispositivo': 'WEMOS-D1-01',
      'medido_ms': 1764770000000,
      'recibido_ms': 1764770400000,
      'retrasado': true,
      'mediciones': {'temperatura_c': 9, 'luz_pct': 40.5},
    })!;
    expect(l.mediciones, {'temperatura_c': 9.0, 'luz_pct': 40.5});
    expect(l.retrasado, isTrue);
    expect(LecturaLocal.desdeApi({'id': 'x', 'mediciones': {}}), isNull);
  });

  test('estado de la cama solo con sensor en la paja (HU-002)', () {
    expect(niveles({'temperatura_c': 15, 'humedad_pct': 70}).containsKey('estado_cama'), isFalse);
    expect(niveles({'humedad_cama_pct': 50})['estado_cama'], NivelIndice.optimo);
    expect(niveles({'humedad_cama_pct': 65})['estado_cama'], NivelIndice.atencion);
    expect(niveles({'humedad_cama_pct': 80})['estado_cama'], NivelIndice.riesgo);
    // Índice de barro (Atterberg, LL 40 % / LP 20 %): solo con el sensor de agua del suelo.
    expect(niveles({'temperatura_c': 15, 'humedad_pct': 70}).containsKey('barro'), isFalse);
    expect(niveles({'humedad_suelo_pct': 18})['barro'], NivelIndice.optimo);
    expect(niveles({'humedad_suelo_pct': 26})['barro'], NivelIndice.atencion);
    expect(niveles({'humedad_suelo_pct': 32})['barro'], NivelIndice.riesgo);
    expect(niveles({'humedad_suelo_pct': 45})['barro'], NivelIndice.peligro);  });
}
