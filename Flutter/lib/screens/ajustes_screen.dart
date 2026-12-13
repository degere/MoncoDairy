import 'package:flutter/material.dart';

import '../core/auth_service.dart';
import '../core/config.dart';
import '../core/theme.dart';
import '../data/api_client.dart';
import '../data/sync_service.dart';
import '../widgets/common.dart';
import '../widgets/salud_widgets.dart';
import 'login_screen.dart';
import 'corrales_config_screen.dart';
import 'reportes_screen.dart';
import 'usuarios_screen.dart';

/// Ajustes. Cada sección aparece solo si el rol tiene el permiso correspondiente
/// (los permisos vienen firmados por Django dentro del token).
class AjustesScreen extends StatelessWidget {
  const AjustesScreen({super.key});

  /// Al abrir Ajustes por primera vez se renuevan los tokens, así los permisos
  /// (y un rol cambiado por el administrador) se ven sin cerrar sesión.
  static bool _permisosRenovados = false;

  @override
  Widget build(BuildContext context) {
    if (!_permisosRenovados) {
      _permisosRenovados = true;
      Future.microtask(AuthService.instance.refrescarTokens);
    }
    return ValueListenableBuilder<SesionUsuario?>(
      valueListenable: AuthService.instance.sesion,
      builder: (context, sesion, _) {
        if (sesion == null) return const SizedBox.shrink();
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Ajustes',
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: AppColors.green)),
            const SizedBox(height: 12),
            _seccion('Cuenta'),
            AppCard(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(sesion.nombre,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(sesion.email,
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.textMuted)),
                    const SizedBox(height: 8),
                    Pill(sesion.rolLegible,
                        bg: AppColors.greenSoft, fg: AppColors.green),
                    const SizedBox(height: 8),
                    Text(_descripcionRol(sesion),
                        style: const TextStyle(fontSize: 12)),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.logout),
                      label: const Text('Cerrar sesión en este teléfono'),
                      onPressed: () => _cerrarSesion(context),
                    ),
                  ]),
            ),
            if (sesion.puede('ver_indices')) ...[
              const SizedBox(height: 16),
              _seccion('Sincronización'),
              const _TarjetaSincronizacion(),
            ],
            if (sesion.puede('configurar_servidor')) ...[
              const SizedBox(height: 16),
              _seccion('Servidor'),
              const _TarjetaServidor(),
            ],
            if (sesion.puede('editar_umbrales')) ...[
              const SizedBox(height: 16),
              _seccion('Índices de salud'),
              AppCard(
                onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const CorralesConfigScreen())),
                child: const Row(children: [
                  Icon(Icons.tune, color: AppColors.green),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                        'Edad de los terneros por corral\nAjusta la zona de confort térmico de cada corral',
                        style: TextStyle(fontSize: 13)),
                  ),
                  Icon(Icons.chevron_right),
                ]),
              ),
            ],
            if (sesion.puede('ver_reportes')) ...[
              const SizedBox(height: 16),
              _seccion('Reportes'),
              AppCard(
                onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ReportesScreen())),
                child: const Row(children: [
                  Icon(Icons.insert_chart_outlined, color: AppColors.green),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                        'Reportes ambientales\nDía, semana, mes o año, según los datos disponibles',
                        style: TextStyle(fontSize: 13)),
                  ),
                  Icon(Icons.chevron_right),
                ]),
              ),
            ],
            if (sesion.puede('gestionar_usuarios')) ...[
              const SizedBox(height: 16),
              _seccion('Administración'),
              AppCard(
                onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const UsuariosScreen())),
                child: const Row(children: [
                  Icon(Icons.manage_accounts, color: AppColors.green),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                        'Usuarios y roles\nAutorizar correos, cambiar roles o desactivar',
                        style: TextStyle(fontSize: 13)),
                  ),
                  Icon(Icons.chevron_right),
                ]),
              ),
            ],
            const SizedBox(height: 16),
            _seccion('Acerca de'),
            const AppCard(
              child: Text(
                  'MoncoDairy Sense 0.1.0 · AgroSalud Tech\nAgrícola Moncopulli — Proyecto Integrado',
                  style: TextStyle(fontSize: 12)),
            ),
          ],
        );
      },
    );
  }

  static String _descripcionRol(SesionUsuario s) {
    final permitido = <String>[
      if (s.puede('ver_indices')) 'ver lecturas e índices de salud',
      if (s.puede('recibir_alertas')) 'recibir alertas',
      if (s.puede('ver_maternidad')) 'ver el corral de partos',
      if (s.puede('ver_reportes')) 'ver reportes ambientales',
      if (s.puede('gestionar_usuarios')) 'gestionar usuarios',
    ];
    return permitido.isEmpty
        ? 'Tu rol tiene acceso de consulta a los corrales.'
        : 'Tu rol puede: ${permitido.join(', ')}.';
  }

  Widget _seccion(String titulo) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(titulo.toUpperCase(),
            style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textMuted)),
      );

  Future<void> _cerrarSesion(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: const Text(
            'Se borrarán tu PIN y los datos guardados en este teléfono. '
            'Para volver a entrar necesitarás internet e ingresar con Google.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Cerrar sesión')),
        ],
      ),
    );
    if (ok != true) return;
    await AuthService.instance.cerrarCuenta();
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
  }
}

class _TarjetaSincronizacion extends StatelessWidget {
  const _TarjetaSincronizacion();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<EstadoSync>(
      valueListenable: SyncService.instance.estado,
      builder: (_, e, __) => AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const ConexionBadge(),
          const SizedBox(height: 6),
          Text('Última sincronización: ${haceCuanto(e.ultimaSync)}',
              style: const TextStyle(fontSize: 12)),
          Text(
              'Se sincroniza cada ${SyncService.intervalo.inSeconds} s con la app abierta '
              'y cada ~15 min en segundo plano.',
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
          if (e.error != null)
            Text(e.error!,
                style: const TextStyle(fontSize: 12, color: AppColors.red)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.sync),
            label: const Text('Sincronizar ahora'),
            onPressed:
                e.sincronizando ? null : SyncService.instance.sincronizarAhora,
          ),
        ]),
      ),
    );
  }
}

class _TarjetaServidor extends StatefulWidget {
  const _TarjetaServidor();

  @override
  State<_TarjetaServidor> createState() => _TarjetaServidorState();
}

class _TarjetaServidorState extends State<_TarjetaServidor> {
  String? _resultado;
  bool _probando = false;

  Future<void> _probar() async {
    setState(() => _probando = true);
    String r;
    try {
      await ApiClient.instance.get('/api/salud/');
      r = 'Conexión correcta con el servidor.';
    } on ApiException catch (e) {
      r = e.mensaje;
    }
    if (mounted)
      setState(() {
        _resultado = r;
        _probando = false;
      });
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Dirección de Django',
            style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
        Text(AppConfig.apiBaseUrl,
            style: const TextStyle(fontWeight: FontWeight.w600)),
        const Text('Se define al compilar (config/dev.json).',
            style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
        if (_resultado != null) ...[
          const SizedBox(height: 6),
          Text(_resultado!, style: const TextStyle(fontSize: 12))
        ],
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.network_check),
          label: const Text('Probar conexión'),
          onPressed: _probando ? null : _probar,
        ),
      ]),
    );
  }
}
