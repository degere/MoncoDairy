import 'dart:convert';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

import 'alert_service.dart';

/// Una lectura de un nodo, tal como la guarda el teléfono.
class LecturaLocal {
  final String id;
  final int corralId;
  final String dispositivo;
  final int medidoMs; // hora de la medición
  final int recibidoMs; // hora de llegada al servidor
  final Map<String, double> mediciones;
  final bool retrasado; // venía del buffer offline del nodo

  const LecturaLocal({
    required this.id,
    required this.corralId,
    required this.dispositivo,
    required this.medidoMs,
    required this.recibidoMs,
    required this.mediciones,
    this.retrasado = false,
  });

  DateTime get medido => DateTime.fromMillisecondsSinceEpoch(medidoMs);

  /// Desde la respuesta de Django (/api/telemetria/sync/).
  static LecturaLocal? desdeApi(Map<String, dynamic> j) {
    final crudas = j['mediciones'];
    if (crudas is! Map) return null;
    final mediciones = <String, double>{
      for (final e in crudas.entries)
        if (e.value is num) '${e.key}': (e.value as num).toDouble(),
    };
    final recibido = (j['recibido_ms'] as num?)?.toInt();
    final medido = (j['medido_ms'] as num?)?.toInt() ?? recibido;
    if (mediciones.isEmpty || medido == null || j['id'] == null) return null;
    return LecturaLocal(
      id: '${j['id']}',
      corralId: (j['corral_id'] as num?)?.toInt() ?? 1,
      dispositivo: '${j['dispositivo'] ?? ''}',
      medidoMs: medido,
      recibidoMs: recibido ?? medido,
      mediciones: mediciones,
      retrasado: j['retrasado'] == true,
    );
  }

  Map<String, Object?> aFila() => {
        'id': id,
        'corral_id': corralId,
        'dispositivo': dispositivo,
        'medido_ms': medidoMs,
        'recibido_ms': recibidoMs,
        'mediciones': jsonEncode(mediciones),
        'retrasado': retrasado ? 1 : 0,
      };

  static LecturaLocal desdeFila(Map<String, Object?> f) {
    final m = jsonDecode(f['mediciones'] as String) as Map<String, dynamic>;
    return LecturaLocal(
      id: f['id'] as String,
      corralId: f['corral_id'] as int,
      dispositivo: f['dispositivo'] as String,
      medidoMs: f['medido_ms'] as int,
      recibidoMs: f['recibido_ms'] as int,
      mediciones: m.map((k, v) => MapEntry(k, (v as num).toDouble())),
      retrasado: f['retrasado'] == 1,
    );
  }
}

/// Base local SQLite cifrada con SQLCipher (AES-256): la interfaz siempre lee de aquí (Offline-First).
/// La clave es aleatoria, se crea en el primer uso y vive solo en el almacenamiento seguro del teléfono.
class LocalDb {
  LocalDb._();
  static final LocalDb instance = LocalDb._();

  static const diasRetencion = 7;
  static const _almacen = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  static const _kClaveDb = 'db_clave_sqlcipher';
  Future<Database>? _abriendo;

  Future<Database> get _base => _abriendo ??= _abrir();

  Future<String> _clave() async {
    var c = await _almacen.read(key: _kClaveDb);
    if (c == null || c.isEmpty) {
      final r = Random.secure();
      c = base64UrlEncode(List<int>.generate(32, (_) => r.nextInt(256)));
      await _almacen.write(key: _kClaveDb, value: c);
    }
    return c;
  }

  Future<Database> _abrir() async {
    final ruta = p.join(await getDatabasesPath(), 'moncodairy.db');
    final clave = await _clave();
    try {
      return await _abrirCon(ruta, clave);
    } on DatabaseException {
      // Base anterior sin cifrar (o clave perdida): es solo una copia de lo que tiene Django,
      // así que se recrea cifrada y la próxima sincronización la vuelve a llenar.
      await deleteDatabase(ruta);
      return _abrirCon(ruta, clave);
    }
  }

  Future<Database> _abrirCon(String ruta, String clave) => openDatabase(
        ruta,
        password: clave,
        version: 2,
        onUpgrade: (db, anterior, _) async {
          if (anterior < 2) await _crearTablaAlertas(db);
        },
        onCreate: (db, _) async {
          await _crearTablaAlertas(db);
          await db.execute('''
            CREATE TABLE lecturas (
              id TEXT PRIMARY KEY,
              corral_id INTEGER NOT NULL,
              dispositivo TEXT NOT NULL,
              medido_ms INTEGER NOT NULL,
              recibido_ms INTEGER NOT NULL,
              mediciones TEXT NOT NULL,
              retrasado INTEGER NOT NULL DEFAULT 0
            )''');
          await db.execute(
              'CREATE INDEX idx_lecturas_corral ON lecturas(corral_id, medido_ms)');
          await db.execute(
              'CREATE TABLE meta (clave TEXT PRIMARY KEY, valor TEXT NOT NULL)');
        },
      );

  static Future<void> _crearTablaAlertas(Database db) async {
    await db.execute('''
      CREATE TABLE alertas (
        id TEXT PRIMARY KEY,
        corral_id INTEGER NOT NULL,
        indice_id TEXT NOT NULL,
        nivel INTEGER NOT NULL,
        titulo TEXT NOT NULL,
        mensaje TEXT NOT NULL,
        recomendacion TEXT NOT NULL,
        inicio_ms INTEGER NOT NULL,
        actualizada_ms INTEGER NOT NULL,
        activa INTEGER NOT NULL,
        resuelta_ms INTEGER
      )''');
  }

  // ----------------------------------------------------------------- alertas
  Future<List<AlertaSalud>> alertasActivas() async {
    final db = await _base;
    final filas = await db.query('alertas',
        where: 'activa = 1', orderBy: 'nivel DESC, inicio_ms ASC');
    return filas.map(AlertaSalud.desdeFila).toList();
  }

  Future<List<AlertaSalud>> alertasResueltas({int limite = 30}) async {
    final db = await _base;
    final filas = await db.query('alertas',
        where: 'activa = 0', orderBy: 'resuelta_ms DESC', limit: limite);
    return filas.map(AlertaSalud.desdeFila).toList();
  }

  /// Una alerta resuelta que vuelve a aparecer reemplaza al registro anterior (mismo id).
  Future<void> guardarAlerta(AlertaSalud a) async {
    final db = await _base;
    await db.insert('alertas', a.aFila(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> resolverAlerta(String id, DateTime cuando) async {
    final db = await _base;
    await db.update(
        'alertas', {'activa': 0, 'resuelta_ms': cuando.millisecondsSinceEpoch},
        where: 'id = ?', whereArgs: [id]);
  }

  /// Inserta o reemplaza (el id viene del servidor, así reintentos no duplican).
  Future<void> guardarLecturas(List<LecturaLocal> lecturas) async {
    if (lecturas.isEmpty) return;
    final db = await _base;
    final batch = db.batch();
    for (final l in lecturas) {
      batch.insert('lecturas', l.aFila(),
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  /// Última lectura de cada corral que tiene datos reales.
  Future<Map<int, LecturaLocal>> ultimasPorCorral() async {
    final db = await _base;
    final filas = await db.rawQuery('''
      SELECT l.* FROM lecturas l
      WHERE l.medido_ms = (SELECT MAX(medido_ms) FROM lecturas WHERE corral_id = l.corral_id)''');
    return {
      for (final f in filas) f['corral_id'] as int: LecturaLocal.desdeFila(f)
    };
  }

  Future<List<LecturaLocal>> historial(int corralId, Duration ventana) async {
    final db = await _base;
    final desde = DateTime.now().subtract(ventana).millisecondsSinceEpoch;
    final filas = await db.query('lecturas',
        where: 'corral_id = ? AND medido_ms >= ?',
        whereArgs: [corralId, desde],
        orderBy: 'medido_ms ASC');
    return filas.map(LecturaLocal.desdeFila).toList();
  }

  Future<void> purgarAntiguas() async {
    final db = await _base;
    final limite = DateTime.now()
        .subtract(const Duration(days: diasRetencion))
        .millisecondsSinceEpoch;
    await db.delete('lecturas', where: 'medido_ms < ?', whereArgs: [limite]);
  }

  Future<String?> leerMeta(String clave) async {
    final db = await _base;
    final f = await db.query('meta',
        where: 'clave = ?', whereArgs: [clave], limit: 1);
    return f.isEmpty ? null : f.first['valor'] as String;
  }

  Future<void> escribirMeta(String clave, String valor) async {
    final db = await _base;
    await db.insert('meta', {'clave': clave, 'valor': valor},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Al cerrar sesión o cambiar de cuenta.
  Future<void> borrarTodo() async {
    final db = await _base;
    await db.delete('lecturas');
    await db.delete('meta');
    await db.delete('alertas');
  }
}
