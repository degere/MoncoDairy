import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/theme.dart';
import 'avisos_screen.dart';
import 'corrales_screen.dart';
import 'historial_screen.dart';
import 'sensores_screen.dart';

class HomeShell extends StatefulWidget {
  final String usuario;
  const HomeShell({super.key, required this.usuario});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _tabs = [
    (FontAwesomeIcons.tableCellsLarge, 'Corrales'),
    (FontAwesomeIcons.triangleExclamation, 'Avisos'),
    (FontAwesomeIcons.temperatureHalf, 'Sensores'),
    (FontAwesomeIcons.clockRotateLeft, 'Historial'),
  ];

  @override
  Widget build(BuildContext context) {
    final pages = [
      CorralesScreen(usuario: widget.usuario),
      const AvisosScreen(),
      const SensoresScreen(),
      const HistorialScreen(),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          decoration: BoxDecoration(color: Colors.white, borderRadius: const BorderRadius.vertical(top: Radius.circular(28)), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 18, offset: const Offset(0, -4))]),
          child: Row(
            children: List.generate(_tabs.length, (i) {
              final sel = i == _index;
              return Expanded(
                child: Semantics(
                  button: true,
                  selected: sel,
                  label: _tabs[i].$2,
                  child: ExcludeSemantics(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => setState(() => _index = i),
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
                          FaIcon(_tabs[i].$1, color: sel ? Colors.white : AppColors.textMuted, size: 26),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(_tabs[i].$2,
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
  }
}
