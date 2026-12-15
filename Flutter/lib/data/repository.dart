import 'dart:convert';
import 'dart:math';
import '../models/models.dart';
import '../core/auth_service.dart';
import '../core/config.dart';
import '../core/indices.dart';
import 'local_db.dart';

/// Contrato de datos de la app. La interfaz solo conoce esta clase.
///  - [MockRepository]: todo simulado (modo testeo).
///  - [LocalRepository]: lee de la base local SQLite que llena [SyncService]
///    (Offline-First). Los corrales sin nodo siguen simulados.
abstract class Repository {
  static Repository instance = MockRepository();

  Future<bool> login(String usuario, String pin);
  Future<List<Corral>> getCorrales();
  Future<List<Sensor>> getSensores();
  Future<List<Aviso>> getAvisos();

  /// Lecturas de humedad de las últimas 24 h.
  Future<List<double>> getHumedad24h(int corralId);
}

class MockRepository implements Repository {
  static const _hum = [
    82,
    65,
    85,
    70,
    55,
    78,
    62,
    90,
    48,
    73,
    80,
    58,
    88,
    66,
    52,
    76,
    83,
    60,
    68,
    79
  ];
  static const _temp = [
    9,
    12,
    8,
    11,
    14,
    10,
    13,
    7,
    15,
    11,
    9,
    13,
    8,
    12,
    14,
    10,
    9,
    13,
    12,
    10
  ];

  @override
  Future<bool> login(String usuario, String pin) async {
    await Future.delayed(const Duration(milliseconds: 400));
    return usuario.trim().isNotEmpty && pin.length == 6;
  }

  @override
  Future<List<Corral>> getCorrales() async {
    return List.generate(20, (i) {
      return Corral(
        id: i + 1,
        nombre: 'Corral ${i + 1}',
        descripcion: i == 2 ? 'Galpón de partos' : 'Galpón ${i + 1}',
        mediciones: {
          'humedad_pct': _hum[i].toDouble(),
          'temperatura_c': _temp[i].toDouble()
        },
      );
    });
  }

  @override
  Future<List<Sensor>> getSensores() async {
    final lista = <Sensor>[];
    for (var i = 1; i <= 20; i++) {
      final n = i.toString().padLeft(3, '0');
      lista.add(Sensor(
        'S-H-$n',
        'Humedad Corral $i',
        i == 4 || i == 16
            ? EstadoSensor.inactivo
            : i == 8
                ? EstadoSensor.revisar
                : EstadoSensor.activo,
      ));
      lista.add(Sensor('S-T-$n', 'Temperatura Corral $i', EstadoSensor.activo));
    }
    return lista;
  }

  @override
  Future<List<Aviso>> getAvisos() async {
    return const [
      Aviso(
          id: 1,
          titulo: 'Corral 3 — Humedad alta',
          detalle: 'Humedad 85% — Camas húmedas',
          tiempo: 'Hace 15 minutos',
          pendiente: true),
      Aviso(
          id: 2,
          titulo: 'Corral 8 — Humedad alta',
          detalle: 'Humedad 90% — Camas muy húmedas',
          tiempo: 'Hace 30 minutos',
          pendiente: true),
      Aviso(
          id: 3,
          titulo: 'Corral 13 — Humedad alta',
          detalle: 'Humedad 88% — Camas húmedas',
          tiempo: 'Hace 1 hora',
          pendiente: true),
      Aviso(
          id: 4,
          titulo: 'Corral 7 — Humedad alta',
          detalle: 'Humedad 82% — Camas húmedas',
          tiempo: 'Hace 2 horas',
          pendiente: false,
          resueltoTexto: 'Hace 1 hora'),
      Aviso(
          id: 5,
          titulo: 'Corral 17 — Humedad alta',
          detalle: 'Humedad 83% — Camas húmedas',
          tiempo: 'Hace 4 horas',
          pendiente: false,
          resueltoTexto: 'Hace 3 horas'),
      Aviso(
          id: 6,
          titulo: 'Corral 11 — Humedad alta',
          detalle: 'Humedad 80% — Camas húmedas',
          tiempo: 'Hace 6 horas',
          pendiente: false,
          resueltoTexto: 'Hace 5 horas'),
      Aviso(
          id: 7,
          titulo: 'Corral 12 — Temperatura baja',
          detalle: 'Temperatura 8°C — Camas frías',
          tiempo: 'Ayer 06:30',
          pendiente: false,
          resueltoTexto: 'Ayer 08:15'),
      Aviso(
          id: 8,
          titulo: 'Corral 3 — Humedad en aumento',
          detalle: 'Subió de 70% a 84% en 2 horas',
          tiempo: 'Ayer 14:20',
          pendiente: false,
          resueltoTexto: 'Ayer 16:00'),
      Aviso(
          id: 9,
          titulo: 'Corral 19 — Humedad alta',
          detalle: 'Humedad 79% — Camas húmedas',
          tiempo: 'Ayer 18:45',
          pendiente: false,
          resueltoTexto: 'Ayer 20:30'),
      Aviso(
          id: 10,
          titulo: 'Corral 5 — Temperatura baja',
          detalle: 'Temperatura 9°C — Camas frías',
          tiempo: 'Hace 2 días',
          pendiente: false,
          resueltoTexto: 'Hace 2 días'),
    ];
  }

  @override
  Future<List<double>> getHumedad24h(int corralId) async {
    final actual = _hum[corralId - 1].toDouble();
    return List.generate(
        25, (i) => actual - 6 + 6 * (i / 24) + sin(i / 3 + corralId));
  }
}

/// Offline-First: los corrales con nodo muestran la última lectura guardada en el teléfono,
/// con o sin conexión. En la versión de demostración los corrales sin nodo se muestran
/// simulados; en release solo aparecen corrales con sensores reales (AppConfig.mostrarSimulados).
class LocalRepository extends MockRepository {
  static const _kConfigCorrales = 'config_corrales';

  /// Configuración por corral sincronizada desde Django: {id: {edad_dias, nombre}}.
  Future<Map<int, Map<String, dynamic>>> _configuracion() async {
    final raw = await LocalDb.instance.leerMeta(_kConfigCorrales);
    if (raw == null) return const {};
    try {
      final lista = jsonDecode(raw) as List;
      return {
        for (final c in lista.whereType<Map<String, dynamic>>())
          (c['corral_id'] as num).toInt(): c,
      };
    } catch (_) {
      return const {};
    }
  }

  static Future<void> guardarConfiguracion(String json) =>
      LocalDb.instance.escribirMeta(_kConfigCorrales, json);

  @override
  Future<List<Corral>> getCorrales() async {
    final config = await _configuracion();
    // Sin permiso ver_indices no se muestran lecturas reales (aunque quedaran de otro rol).
    final sesion = await AuthService.instance.sesionGuardada();
    final veLecturas = sesion?.puede('ver_indices') ?? false;
    final ultimas = veLecturas ? await LocalDb.instance.ultimasPorCorral() : <int, LecturaLocal>{};

    final List<Corral> base;
    if (AppConfig.mostrarSimulados) {
      base = await super.getCorrales();
    } else {
      final ids = ultimas.keys.toList()..sort();
      base = [
        for (final id in ids)
          Corral(id: id, nombre: 'Corral $id', descripcion: 'Galpón $id', mediciones: const {}),
      ];
    }
    return [
      for (final c in base)
        _aplicar(
          ultimas[c.id] == null ? c : c.conMediciones(ultimas[c.id]!.mediciones, ultimas[c.id]!.medido),
          config[c.id],
        ),
    ];
  }

  Corral _aplicar(Corral c, Map<String, dynamic>? cfg) => cfg == null
      ? c
      : c.conConfiguracion(edadDias: (cfg['edad_dias'] as num?)?.toInt(), nombre: cfg['nombre'] as String?);

  /// Un "sensor" por variable medida en cada corral con nodo, con su estado según la última lectura.
  @override
  Future<List<Sensor>> getSensores() async {
    final sesion = await AuthService.instance.sesionGuardada();
    final reales = <Sensor>[];
    if (sesion?.puede('ver_indices') ?? false) {
      final ultimas = await LocalDb.instance.ultimasPorCorral();
      for (final l in ultimas.values) {
        final edad = DateTime.now().difference(l.medido);
        final estado = edad.inMinutes < 10
            ? EstadoSensor.activo
            : edad.inHours < 1
                ? EstadoSensor.revisar
                : EstadoSensor.inactivo;
        for (final clave in l.mediciones.keys) {
          reales.add(Sensor(
            '${l.dispositivo} · $clave',
            '${variablesSensor[clave]?.nombre ?? clave} — Corral ${l.corralId}',
            estado,
          ));
        }
      }
    }
    return [...reales, if (AppConfig.mostrarSimulados) ...await super.getSensores()];
  }

  /// Historial real de alertas (activas y resueltas) guardado en el teléfono.
  @override
  Future<List<Aviso>> getAvisos() async {
    final activas = await LocalDb.instance.alertasActivas();
    final resueltas = await LocalDb.instance.alertasResueltas(limite: 100);
    String hace(DateTime? t) {
      if (t == null) return '';
      final d = DateTime.now().difference(t);
      if (d.inMinutes < 60) return 'Hace ${d.inMinutes} min';
      if (d.inHours < 24) return 'Hace ${d.inHours} h';
      return 'Hace ${d.inDays} días';
    }

    return [
      for (final a in [...activas, ...resueltas])
        Aviso(
          id: a.idNotificacion,
          titulo: a.titulo,
          detalle: a.mensaje,
          tiempo: hace(a.inicio),
          pendiente: a.activa,
          resueltoTexto: a.activa ? null : hace(a.resuelta),
        ),
    ];
  }

  @override
  Future<List<double>> getHumedad24h(int corralId) async {
    final lecturas = await LocalDb.instance.historial(corralId, const Duration(hours: 24));
    final serie = [
      for (final l in lecturas)
        if (l.mediciones['humedad_pct'] case final h?) h
    ];
    if (serie.length < 2) {
      if (AppConfig.mostrarSimulados) return super.getHumedad24h(corralId);
      return serie;
    }
    if (serie.length <= 25) return serie;
    final paso = serie.length / 25;
    return List.generate(25, (i) => serie[(i * paso).floor()]);
  }
}
