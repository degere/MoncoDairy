import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../core/auth_service.dart';
import '../core/theme.dart';
import '../data/api_repository.dart' show kApiBaseUrl;
import '../widgets/common.dart';

/// Roles que el administrador puede asignar (los permisos de cada uno los define Django).
const rolesAsignables = {
  'ADMINISTRADOR': 'Administrador',
  'VETERINARIO': 'Veterinario',
  'PARTERO': 'Partero',
  'TERNERERO': 'Ternerero',
  'LECHERO': 'Lechero',
};

class _ErrorApi implements Exception {
  final String mensaje;
  _ErrorApi(this.mensaje);
  @override
  String toString() => mensaje;
}

/// Llamada autenticada a Django. Si el token venció, lo renueva una vez y reintenta.
Future<dynamic> _llamar(String metodo, String ruta, [Map<String, dynamic>? cuerpo]) async {
  Future<http.Response> enviar() async {
    final token = await AuthService.instance.sesionGuardada().then((s) => s?.accessToken ?? '');
    final uri = Uri.parse('$kApiBaseUrl$ruta');
    final cabeceras = {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'};
    final texto = cuerpo == null ? null : jsonEncode(cuerpo);
    final f = switch (metodo) {
      'POST' => http.post(uri, headers: cabeceras, body: texto),
      'PATCH' => http.patch(uri, headers: cabeceras, body: texto),
      _ => http.get(uri, headers: cabeceras),
    };
    return f.timeout(const Duration(seconds: 12));
  }

  try {
    var r = await enviar();
    if (r.statusCode == 401 && await AuthService.instance.refrescarTokens()) r = await enviar();
    final datos = r.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
    if (r.statusCode >= 200 && r.statusCode < 300) return datos;
    if (r.statusCode == 403) throw _ErrorApi('Tu rol no tiene permiso para esta acción.');
    if (datos is Map) {
      final e = datos['error'] ?? datos['detail'] ?? datos.values.first;
      throw _ErrorApi('${e is List ? e.first : e}');
    }
    throw _ErrorApi('El servidor respondió ${r.statusCode}.');
  } on _ErrorApi {
    rethrow;
  } catch (_) {
    throw _ErrorApi('No se pudo conectar con el servidor.');
  }
}

class _Usuario {
  final int id;
  final String nombre, email, rol;
  final bool activo;
  _Usuario(Map<String, dynamic> j)
      : id = j['id'] as int,
        nombre = '${j['nombre'] ?? ''}',
        email = '${j['email'] ?? ''}',
        rol = '${j['rol_nombre'] ?? ''}'.toUpperCase(),
        activo = j['activo'] == true;
}

/// Gestión de correos autorizados (solo con el permiso gestionar_usuarios).
/// Requiere conexión: autorizar a alguien no puede quedar pendiente en un solo teléfono.
class UsuariosScreen extends StatefulWidget {
  const UsuariosScreen({super.key});

  @override
  State<UsuariosScreen> createState() => _UsuariosScreenState();
}

class _UsuariosScreenState extends State<UsuariosScreen> {
  late Future<List<_Usuario>> _carga = _cargar();

  Future<List<_Usuario>> _cargar() async {
    final datos = await _llamar('GET', '/api/usuarios/') as List;
    return [for (final j in datos) _Usuario(j as Map<String, dynamic>)];
  }

  void _recargar() => setState(() => _carga = _cargar());

  void _avisar(String texto) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));

  Future<void> _ejecutar(Future<void> Function() accion, String exito) async {
    try {
      await accion();
      _avisar(exito);
      _recargar();
    } on _ErrorApi catch (e) {
      _avisar(e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<SesionUsuario?>(
      future: AuthService.instance.sesionGuardada(),
      builder: (context, ses) {
        final miCorreo = ses.data?.email.toLowerCase();
        return Scaffold(
          appBar: AppBar(title: const Text('Usuarios y roles', style: TextStyle(fontSize: 16))),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _agregar,
            icon: const Icon(Icons.person_add),
            label: const Text('Autorizar correo'),
          ),
          body: FutureBuilder<List<_Usuario>>(
            future: _carga,
            builder: (_, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.cloud_off, size: 40, color: AppColors.textMuted),
                      const SizedBox(height: 8),
                      Text('${snap.error}\nLa gestión de usuarios necesita conexión con el servidor.',
                          textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      OutlinedButton(onPressed: _recargar, child: const Text('Reintentar')),
                    ]),
                  ),
                );
              }
              final usuarios = snap.data!;
              return RefreshIndicator(
                onRefresh: () async => _recargar(),
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                  itemCount: usuarios.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final u = usuarios[i];
                    final soyYo = u.email.toLowerCase() == miCorreo;
                    return AppCard(
                      onTap: () => _editarRol(u, soyYo),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(soyYo ? '${u.nombre} (tú)' : u.nombre,
                                style: TextStyle(
                                    fontWeight: FontWeight.w600, color: u.activo ? null : AppColors.textMuted)),
                            Text(u.email, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                            const SizedBox(height: 4),
                            Pill(rolesAsignables[u.rol] ?? u.rol,
                                bg: u.activo ? AppColors.greenSoft : const Color(0xFFEDEDED),
                                fg: u.activo ? AppColors.green : AppColors.textMuted),
                          ]),
                        ),
                        Column(children: [
                          Switch(
                            value: u.activo,
                            onChanged: soyYo
                                ? null
                                : (v) => _ejecutar(
                                      () => _llamar('PATCH', '/api/usuarios/${u.id}/', {'activo': v}),
                                      v ? '${u.email} reactivado.' : '${u.email} desactivado.',
                                    ),
                          ),
                          Text(u.activo ? 'Activo' : 'Desactivado', style: const TextStyle(fontSize: 10)),
                        ]),
                      ]),
                    );
                  },
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _agregar() async {
    final emailCtrl = TextEditingController();
    final nombreCtrl = TextEditingController();
    var rol = 'TERNERERO';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('Autorizar correo'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Correo de Google'),
            ),
            TextField(controller: nombreCtrl, decoration: const InputDecoration(labelText: 'Nombre')),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: rol,
              decoration: const InputDecoration(labelText: 'Rol'),
              items: [
                for (final e in rolesAsignables.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setDialog(() => rol = v ?? rol),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Autorizar')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final email = emailCtrl.text.trim();
    await _ejecutar(
      () => _llamar('POST', '/api/usuarios/', {'email': email, 'nombre': nombreCtrl.text.trim(), 'rol': rol}),
      '$email autorizado. Ya puede entrar con Google.',
    );
  }

  Future<void> _editarRol(_Usuario u, bool soyYo) async {
    if (soyYo) {
      _avisar('No puedes cambiar tu propio rol.');
      return;
    }
    final nuevo = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Rol de ${u.nombre}'),
        children: [
          for (final e in rolesAsignables.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, e.key),
              child: Row(children: [
                Icon(e.key == u.rol ? Icons.radio_button_checked : Icons.radio_button_off, size: 18),
                const SizedBox(width: 8),
                Text(e.value),
              ]),
            ),
        ],
      ),
    );
    if (nuevo == null || nuevo == u.rol) return;
    await _ejecutar(
      () => _llamar('PATCH', '/api/usuarios/${u.id}/', {'rol': nuevo}),
      'Rol actualizado. Rige en la próxima renovación de sesión de ${u.nombre}.',
    );
  }
}
