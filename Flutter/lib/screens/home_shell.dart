import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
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
  final FaIconData icono;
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
      _Pestana('corrales', FontAwesomeIcons.tableCellsLarge, 'Corrales',
          CorralesScreen(usuario: widget.usuario)),
      if (puede('recibir_alertas'))
        const _Pestana(
            'avisos', FontAwesomeIcons.triangleExclamation, 'Avisos', AvisosScreen()),
      if (puede('ver_indices'))
        const _Pestana(
            'sensores', FontAwesomeIcons.temperatureHalf, 'Sensores', SensoresScreen()),
      if (puede('ver_indices'))
        const _Pestana(
            'historial', FontAwesomeIcons.clockRotateLeft, 'Historial', HistorialScreen()),
      const _Pestana(
          'ajustes', FontAwesomeIcons.gear, 'Ajustes', AjustesScreen()),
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
          bottomNavigationBar: SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 18, offset: const Offset(0, -4))],
              ),
              child: Row(
                children: List.generate(pestanas.length, (i) {
                  final sel = i == index;
                  return Expanded(
                    child: Semantics(
                      button: true,
                      selected: sel,
                      label: pestanas[i].nombre,
                      child: ExcludeSemantics(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => setState(() => _actual = pestanas[i].id),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            constraints: const BoxConstraints(minHeight: 60),
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            decoration: BoxDecoration(
                              color: sel ? AppColors.green : Colors.transparent,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                              FaIcon(pestanas[i].icono, color: sel ? Colors.white : AppColors.textMuted, size: 24),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(pestanas[i].nombre,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                                      color: sel ? Colors.white : AppColors.textMuted,
                                    )),
                              ),
                            ]),
                          ),
                        ),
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
