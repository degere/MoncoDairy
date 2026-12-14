import '../core/config.dart';
import '../core/indices.dart';

enum Nivel { ok, alerta, critico }

/// Un corral con las últimas mediciones de sus sensores.
/// Las mediciones son genéricas (clave -> valor), así un corral puede tener
/// cualquier combinación de sensores: temperatura_c, humedad_pct, luz_pct, nh3_ppm...
class Corral {
  final int id;
  final String nombre;
  final String descripcion;
  final Map<String, double> mediciones;

  /// true = datos reales del nodo; false = datos simulados (corrales sin sensor todavía).
  final bool enVivo;
  final DateTime? actualizado;

  /// Edad típica de los terneros del corral: cambia la zona termoneutral.
  final int edadDias;

  const Corral({
    required this.id,
    required this.nombre,
    required this.descripcion,
    required this.mediciones,
    this.enVivo = false,
    this.actualizado,
    this.edadDias = edadDiasPorDefecto,
  });

  /// Galpón de partos: solo visible con el permiso ver_maternidad.
  bool get esMaternidad => AppConfig.corralesMaternidad.contains(id);

  double? get humedad => mediciones['humedad_pct'];
  double? get temperatura => mediciones['temperatura_c'];

  /// Umbrales según el diseño: <=60 ok, <75 alerta, >=75 crítico.
  Nivel get nivelHumedad {
    final h = humedad;
    if (h == null) return Nivel.ok;
    if (h >= 75) return Nivel.critico;
    if (h > 60) return Nivel.alerta;
    return Nivel.ok;
  }

  /// Rango óptimo de temperatura: 12–18 °C.
  bool get temperaturaBaja => (temperatura ?? 99) < 12;

  /// Índices de salud que permiten los sensores presentes (se calculan en el teléfono).
  List<ResultadoIndice> get indices => calcularIndices(
        mediciones,
        edadDias: edadDias,
        horaLocal: (actualizado ?? DateTime.now()).toLocal().hour,
      );

  /// Índices que se activarían si se conecta el sensor que falta.
  List<IndicePendiente> get pendientes => indicesPendientes(mediciones);

  /// Aplica la configuración del corral guardada en Django (edad de los terneros, nombre).
  Corral conConfiguracion({int? edadDias, String? nombre}) => Corral(
        id: id,
        nombre: (nombre == null || nombre.isEmpty) ? this.nombre : nombre,
        descripcion: descripcion,
        mediciones: mediciones,
        enVivo: enVivo,
        actualizado: actualizado,
        edadDias: edadDias ?? this.edadDias,
      );

  Corral conMediciones(Map<String, double> nuevas, DateTime actualizado) =>
      Corral(
        id: id,
        nombre: nombre,
        descripcion: descripcion,
        mediciones: nuevas,
        enVivo: true,
        actualizado: actualizado,
        edadDias: edadDias,
      );
}

/// Formatea un valor que puede no existir (sensor ausente).
String fmtValor(double? v, String unidad, {int decimales = 0}) =>
    v == null ? '—' : '${v.toStringAsFixed(decimales)}$unidad';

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
