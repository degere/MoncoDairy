import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../core/auth_service.dart';
import '../core/theme.dart';
import '../data/api_client.dart';
import '../widgets/common.dart';

/// Roles que el administrador puede asignar (los permisos de cada uno los define Django).
const rolesAsignables = {
  'ADMINISTRADOR': 'Administrador',
  'VETERINARIO': 'Veterinario',
  'PARTERO': 'Partero',
  'TERNERERO': 'Ternerero',
  'LECHERO': 'Lechero',
};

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
    final datos = await ApiClient.instance.get('/api/usuarios/') as List;
    return [for (final j in datos) _Usuario(j as Map<String, dynamic>)];
  }

  void _recargar() => setState(() => _carga = _cargar());

  void _avisar(String texto) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));

  Future<void> _ejecutar(Future<void> Function() accion, String exito) async {
    try {
      await accion();
      _avisar(exito);
      _recargar();
    } on ApiException catch (e) {
      _avisar(e.mensaje);
    }
  }

  /// Cada rol con su propio color, así se distinguen de un vistazo en la lista.
  static Color _colorRol(String rol) => switch (rol) {
        'ADMINISTRADOR' => AppColors.soil,
        'VETERINARIO' => AppColors.skyDeep,
        'PARTERO' => const Color(0xFFC8432F),
        'TERNERERO' => AppColors.green,
        'LECHERO' => const Color(0xFFE98A2E),
        _ => AppColors.textMuted,
      };

  @override
  Widget build(BuildContext context) {
    final miCorreo = AuthService.instance.sesion.value?.email.toLowerCase();
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _agregar,
        backgroundColor: AppColors.green,
        foregroundColor: Colors.white,
        icon: const FaIcon(FontAwesomeIcons.userPlus, size: 18),
        label: const Text('Autorizar correo', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: Column(children: [
        const EncabezadoSub('Usuarios y roles', subtitulo: 'Quién puede entrar y con qué permisos'),
        Expanded(
          child: FutureBuilder<List<_Usuario>>(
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
                      const FaIcon(FontAwesomeIcons.plugCircleXmark, size: 48, color: AppColors.textMuted),
                      const SizedBox(height: 12),
                      Text('${snap.error}\nLa gestión de usuarios necesita conexión con el servidor.', textAlign: TextAlign.center),
                      const SizedBox(height: 12),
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
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final u = usuarios[i];
                    final soyYo = u.email.toLowerCase() == miCorreo;
                    final color = u.activo ? _colorRol(u.rol) : AppColors.textMuted;
                    return AppCard(
                      onTap: () => _editarRol(u, soyYo),
                      child: Row(children: [
                        Container(
                          width: 46,
                          height: 46,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                          child: Text(u.nombre.trim().isEmpty ? '?' : u.nombre.trim()[0].toUpperCase(),
                              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: Colors.white)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(soyYo ? '${u.nombre} (tú)' : u.nombre,
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: u.activo ? AppColors.text : AppColors.textMuted)),
                            Text(u.email, style: const TextStyle(fontSize: 13, color: AppColors.textMuted)),
                            const SizedBox(height: 6),
                            Pill(rolesAsignables[u.rol] ?? u.rol,
                                bg: u.activo ? color.withValues(alpha: 0.14) : const Color(0xFFEDEDED),
                                fg: u.activo ? color : AppColors.textMuted),
                          ]),
                        ),
                        Column(children: [
                          Switch(
                            value: u.activo,
                            activeThumbColor: Colors.white,
                            activeTrackColor: AppColors.green,
                            onChanged: soyYo
                                ? null
                                : (v) => _ejecutar(
                                      () => ApiClient.instance.patch('/api/usuarios/${u.id}/', {'activo': v}),
                                      v ? '${u.email} reactivado.' : '${u.email} desactivado.',
                                    ),
                          ),
                          Text(u.activo ? 'Activo' : 'Desactivado', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                        ]),
                      ]),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ]),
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
      () => ApiClient.instance.post('/api/usuarios/', {'email': email, 'nombre': nombreCtrl.text.trim(), 'rol': rol}),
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
                FaIcon(e.key == u.rol ? FontAwesomeIcons.solidCircleDot : FontAwesomeIcons.circle,
                    size: 18, color: e.key == u.rol ? AppColors.green : AppColors.textMuted),
                const SizedBox(width: 10),
                Text(e.value, style: const TextStyle(fontSize: 16)),
              ]),
            ),
        ],
      ),
    );
    if (nuevo == null || nuevo == u.rol) return;
    await _ejecutar(
      () => ApiClient.instance.patch('/api/usuarios/${u.id}/', {'rol': nuevo}),
      'Rol actualizado. Rige en la próxima sincronización de ${u.nombre}.',
    );
  }
}
