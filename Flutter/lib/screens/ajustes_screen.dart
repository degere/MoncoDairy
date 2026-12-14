import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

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
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const TituloPantalla('Ajustes', subtitulo: 'Tu cuenta, la conexión y las herramientas de tu rol'),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
              children: [
                _TarjetaCuenta(sesion: sesion, descripcion: _descripcionRol(sesion), onCerrar: () => _cerrarSesion(context)),
                if (sesion.puede('ver_indices')) ...[
                  const SizedBox(height: 20),
                  const SeccionTitulo('Sincronización'),
                  const _TarjetaSincronizacion(),
                ],
                if (sesion.puede('configurar_servidor')) ...[
                  const SizedBox(height: 20),
                  const SeccionTitulo('Servidor'),
                  const _TarjetaServidor(),
                ],
                if (sesion.puede('editar_umbrales')) ...[
                  const SizedBox(height: 20),
                  const SeccionTitulo('Índices de salud'),
                  TarjetaMenu(
                    icono: FontAwesomeIcons.sliders,
                    color: AppColors.skyDeep,
                    titulo: 'Edad de los terneros',
                    descripcion: 'Ajusta la zona de confort térmico de cada corral',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CorralesConfigScreen())),
                  ),
                ],
                if (sesion.puede('ver_reportes')) ...[
                  const SizedBox(height: 20),
                  const SeccionTitulo('Reportes'),
                  TarjetaMenu(
                    icono: FontAwesomeIcons.chartColumn,
                    color: const Color(0xFFE98A2E),
                    titulo: 'Reportes ambientales',
                    descripcion: 'Día, semana, mes o año, según los datos disponibles',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReportesScreen())),
                  ),
                ],
                if (sesion.puede('gestionar_usuarios')) ...[
                  const SizedBox(height: 20),
                  const SeccionTitulo('Administración'),
                  TarjetaMenu(
                    icono: FontAwesomeIcons.userGear,
                    color: AppColors.soil,
                    titulo: 'Usuarios y roles',
                    descripcion: 'Autorizar correos, cambiar roles o desactivar',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const UsuariosScreen())),
                  ),
                ],
                const SizedBox(height: 20),
                const SeccionTitulo('Acerca de'),
                const AppCard(
                  child: Row(children: [
                    IconoCuadro(FontAwesomeIcons.seedling, color: AppColors.greenLight),
                    SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('MoncoDairy Sense 0.1.0', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
                        SizedBox(height: 2),
                        Text('AgroSalud Tech · Agrícola Moncopulli\nProyecto Integrado',
                            style: TextStyle(fontSize: 13.5, color: AppColors.textMuted)),
                      ]),
                    ),
                  ]),
                ),
              ],
            ),
          ),
        ]);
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
    return permitido.isEmpty ? 'Tu rol tiene acceso de consulta a los corrales.' : 'Tu rol puede: ${permitido.join(', ')}.';
  }

  Future<void> _cerrarSesion(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: const Text('Se borrarán tu PIN y los datos guardados en este teléfono. '
            'Para volver a entrar necesitarás internet e ingresar con Google.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cerrar sesión')),
        ],
      ),
    );
    if (ok != true) return;
    await AuthService.instance.cerrarCuenta();
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
  }
}

/// Cuenta: círculo verde con la inicial, nombre, correo, rol y qué puede hacer.
class _TarjetaCuenta extends StatelessWidget {
  final SesionUsuario sesion;
  final String descripcion;
  final VoidCallback onCerrar;
  const _TarjetaCuenta({required this.sesion, required this.descripcion, required this.onCerrar});

  @override
  Widget build(BuildContext context) {
    final inicial = sesion.nombre.trim().isEmpty ? '?' : sesion.nombre.trim()[0].toUpperCase();
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: AppColors.green, shape: BoxShape.circle),
            child: Text(inicial, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(sesion.nombre, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              Text(sesion.email, style: const TextStyle(fontSize: 13.5, color: AppColors.textMuted)),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        Pill(sesion.rolLegible, bg: AppColors.greenSoft, fg: AppColors.green, icon: FontAwesomeIcons.userShield),
        const SizedBox(height: 10),
        Text(descripcion, style: const TextStyle(fontSize: 14.5)),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          icon: const FaIcon(FontAwesomeIcons.rightFromBracket, size: 18),
          label: const Text('Cerrar sesión en este teléfono'),
          onPressed: onCerrar,
        ),
      ]),
    );
  }
}

class _TarjetaSincronizacion extends StatelessWidget {
  const _TarjetaSincronizacion();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<EstadoSync>(
      valueListenable: SyncService.instance.estado,
      builder: (_, e, __) => AppCard(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const IconoCuadro(FontAwesomeIcons.arrowsRotate, color: AppColors.skyDeep),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const ConexionBadge(),
                const SizedBox(height: 2),
                Text('Última sincronización: ${haceCuanto(e.ultimaSync)}', style: const TextStyle(fontSize: 14.5)),
              ]),
            ),
          ]),
          const SizedBox(height: 10),
          Text(
              'Se sincroniza cada ${SyncService.intervalo.inSeconds} s con la app abierta '
              'y cada ~15 min en segundo plano.',
              style: const TextStyle(fontSize: 13.5, color: AppColors.textMuted)),
          if (e.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(e.error!, style: const TextStyle(fontSize: 13.5, color: AppColors.red, fontWeight: FontWeight.w700)),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const FaIcon(FontAwesomeIcons.rotate, size: 18),
            label: const Text('Sincronizar ahora'),
            onPressed: e.sincronizando ? null : SyncService.instance.sincronizarAhora,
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
    if (mounted) {
      setState(() {
        _resultado = r;
        _probando = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const IconoCuadro(FontAwesomeIcons.server, color: AppColors.soil),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Dirección de Django', style: TextStyle(fontSize: 13.5, color: AppColors.textMuted)),
              Text(AppConfig.apiBaseUrl, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        const Text('Se define al compilar (config/dev.json).', style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
        if (_resultado != null) ...[
          const SizedBox(height: 8),
          Text(_resultado!, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
        ],
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const FaIcon(FontAwesomeIcons.networkWired, size: 18),
          label: const Text('Probar conexión'),
          onPressed: _probando ? null : _probar,
        ),
      ]),
    );
  }
}
