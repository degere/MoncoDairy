import 'package:flutter/material.dart';

import '../core/auth_service.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import 'login_screen.dart';
import 'usuarios_screen.dart';

/// Cuenta y administración. Lo que se muestra depende de los permisos que Django firmó en el token.
class AjustesScreen extends StatefulWidget {
  const AjustesScreen({super.key});

  @override
  State<AjustesScreen> createState() => _AjustesScreenState();
}

class _AjustesScreenState extends State<AjustesScreen> {
  late Future<SesionUsuario?> _sesion = AuthService.instance.sesionGuardada();

  @override
  void initState() {
    super.initState();
    // Si el administrador cambió el rol, el token nuevo lo refleja aquí (si hay conexión).
    AuthService.instance.refrescarTokens().then((ok) {
      if (ok && mounted) setState(() => _sesion = AuthService.instance.sesionGuardada());
    });
  }

  List<String> _lista(SesionUsuario s) => [
        if (s.puede('ver_indices')) 'ver lecturas e índices de salud',
        if (s.puede('recibir_alertas')) 'recibir alertas',
        if (s.puede('ver_maternidad')) 'ver el corral de partos',
        if (s.puede('gestionar_sensores')) 'gestionar sensores',
        if (s.puede('editar_umbrales')) 'editar umbrales',
        if (s.puede('gestionar_usuarios')) 'gestionar usuarios',
      ];

  Future<void> _cerrar() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: const Text('Se borrará el PIN de este teléfono. Para volver a entrar necesitarás Google e internet.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cerrar sesión')),
        ],
      ),
    );
    if (ok != true) return;
    await AuthService.instance.cerrarCuenta();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: FutureBuilder<SesionUsuario?>(
        future: _sesion,
        builder: (context, snap) {
          final s = snap.data;
          if (s == null) return const Center(child: CircularProgressIndicator());
          final permisos = _lista(s);
          return ListView(padding: const EdgeInsets.all(16), children: [
            const Text('Ajustes', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.nombre.isEmpty ? s.email : s.nombre,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                Text(s.email, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                const SizedBox(height: 8),
                Pill(s.rolLegible, bg: AppColors.greenSoft, fg: AppColors.green),
                const SizedBox(height: 10),
                Text(
                  permisos.isEmpty ? 'Tu rol no tiene permisos de monitoreo.' : 'Con tu rol puedes: ${permisos.join(', ')}.',
                  style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
                ),
              ]),
            ),
            if (s.puede('gestionar_usuarios')) ...[
              const SizedBox(height: 12),
              AppCard(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const UsuariosScreen())),
                child: const Row(children: [
                  Icon(Icons.manage_accounts, color: AppColors.green),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Usuarios y roles', style: TextStyle(fontWeight: FontWeight.w700)),
                      Text('Autorizar correos, cambiar roles o desactivar cuentas.',
                          style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                    ]),
                  ),
                  Icon(Icons.chevron_right),
                ]),
              ),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: _cerrar, icon: const Icon(Icons.logout), label: const Text('Cerrar sesión')),
          ]);
        },
      ),
    );
  }
}
