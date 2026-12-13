import 'package:flutter/material.dart';
import '../core/auth_service.dart';
import '../core/theme.dart';
import '../data/alert_service.dart';
import '../data/sync_service.dart';
import '../data/tarea_segundo_plano.dart';
import '../widgets/salud_widgets.dart';
import 'ajustes_screen.dart';
import 'avisos_screen.dart';
import 'corrales_screen.dart';
import 'historial_screen.dart';
import 'sensores_screen.dart';

class _Pestana {
  final String id;
  final IconData icono;
  final String nombre;
  final Widget pagina;
  const _Pestana(this.id, this.icono, this.nombre, this.pagina);
}

class HomeShell extends StatefulWidget {
  final String usuario;
  const HomeShell({super.key, required this.usuario});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  String _actual = 'corrales';

  @override
  void initState() {
    super.initState();
    _iniciarServicios();
  }

  Future<void> _iniciarServicios() async {
    final sesion = await AuthService.instance.sesionGuardada();
    await AlertService.instance
        .iniciar(); // carga las alertas guardadas en el teléfono
    await SyncService.instance
        .iniciar(); // pull a Django cada 30 s; la UI lee siempre lo local
    if (sesion?.puede('recibir_alertas') ?? false) {
      await AlertService.instance.pedirPermiso(); // Android 13+
      try {
        await registrarTareaSegundoPlano(); // alertas también con la app cerrada (cada ~15 min)
      } catch (e) {
        debugPrint('No se pudo registrar la tarea en segundo plano: $e');
      }
    } else {
      await cancelarTareaSegundoPlano();
    }
  }

  /// Pestañas según los permisos del rol (RBAC).
  List<_Pestana> _pestanas(SesionUsuario? s) {
    bool puede(String p) => s?.puede(p) ?? false;
    return [
      _Pestana('corrales', Icons.grid_view_rounded, 'Corrales',
          CorralesScreen(usuario: widget.usuario)),
      if (puede('recibir_alertas'))
        const _Pestana(
            'avisos', Icons.warning_amber_rounded, 'Avisos', AvisosScreen()),
      if (puede('ver_indices'))
        const _Pestana(
            'sensores', Icons.thermostat_rounded, 'Sensores', SensoresScreen()),
      if (puede('ver_indices'))
        const _Pestana(
            'historial', Icons.history_rounded, 'Historial', HistorialScreen()),
      const _Pestana(
          'ajustes', Icons.settings_rounded, 'Ajustes', AjustesScreen()),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SesionUsuario?>(
      valueListenable: AuthService.instance.sesion,
      builder: (context, sesion, _) {
        final pestanas = _pestanas(sesion);
        var index = pestanas.indexWhere((p) => p.id == _actual);
        if (index < 0)
          index = 0; // la pestaña ya no está permitida (cambio de rol)
        final recibeAlertas = sesion?.puede('recibir_alertas') ?? false;

        return Scaffold(
          body: SafeArea(
            child: Column(children: [
              const BannerSincronizacion(),
              if (recibeAlertas)
                BannerAlertas(
                    alTocar: () => setState(() => _actual = 'avisos')),
              Expanded(
                  child: IndexedStack(
                      index: index,
                      children: [for (final p in pestanas) p.pagina])),
            ]),
          ),
          bottomNavigationBar: Container(
            decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: AppColors.border))),
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
            child: SafeArea(
              top: false,
              child: Row(
                children: List.generate(pestanas.length, (i) {
                  final sel = i == index;
                  return Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _actual = pestanas[i].id),
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: sel ? AppColors.green : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(pestanas[i].icono,
                              color: sel ? Colors.white : AppColors.textMuted,
                              size: 22),
                          const SizedBox(height: 2),
                          Text(pestanas[i].nombre,
                              style: TextStyle(
                                  fontSize: 11,
                                  color: sel
                                      ? Colors.white
                                      : AppColors.textMuted)),
                        ]),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
        );
      },
    );
  }
}
