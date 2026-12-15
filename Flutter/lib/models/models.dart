import '../core/indices.dart';

enum Nivel { ok, alerta, critico }

class Corral {
  final int id;
  final String nombre;
  final String descripcion;
  final double humedad;
  final double temperatura;

  /// true cuando humedad/temperatura vienen del sensor real y son recientes (Django: en_vivo).
  final bool enVivo;

  /// Segundos desde la lectura real más vieja; null si el dato es simulado.
  final int? antiguedadSegundos;

  /// Dispositivo que envio la lectura real (campo `dispositivo` de /telemetria).
  final String? dispositivo;

  const Corral({
    required this.id,
    required this.nombre,
    required this.descripcion,
    required this.humedad,
    required this.temperatura,
    this.enVivo = false,
    this.antiguedadSegundos,
    this.dispositivo,
  });

  /// Umbrales según el diseño: <=60 ok, <75 alerta, >=75 crítico.
  Nivel get nivelHumedad {
    if (humedad >= 75) return Nivel.critico;
    if (humedad > 60) return Nivel.alerta;
    return Nivel.ok;
  }

  /// Rango óptimo de temperatura: 12–18 °C.
  bool get temperaturaBaja => temperatura < 12;

  /// Mediciones disponibles (clave -> valor). Con el nodo actual: temperatura y humedad.
  Map<String, double> get mediciones => {'temperatura_c': temperatura, 'humedad_pct': humedad};

  /// Índices de salud que permiten los sensores presentes (se calculan en el teléfono).
  List<ResultadoIndice> get indices => calcularIndices(
        mediciones,
        edadDias: edadDiasPorDefecto,
        horaLocal: DateTime.now().hour,
      );

  /// Índices que se activarían si se conecta el sensor que falta.
  List<IndicePendiente> get pendientes => indicesPendientes(mediciones);
}

enum EstadoSensor { activo, inactivo, revisar }

class Sensor {
  final String codigo; // S-H-001
  final String nombre; // Humedad Corral 1
  final EstadoSensor estado;
  const Sensor(this.codigo, this.nombre, this.estado);
}

class Aviso {
  final int id;
  final String titulo;
  final String detalle;
  final String tiempo;
  final bool pendiente;
  final String? resueltoTexto;

  const Aviso({
    required this.id,
    required this.titulo,
    required this.detalle,
    required this.tiempo,
    required this.pendiente,
    this.resueltoTexto,
  });
}

/// Formatea un valor que puede no existir (sensor ausente).
String fmtValor(double? v, String unidad, {int decimales = 0}) => v == null ? '—' : '${v.toStringAsFixed(decimales)}$unidad';
