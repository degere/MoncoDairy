import 'package:flutter/material.dart';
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
    (Icons.grid_view_rounded, 'Corrales'),
    (Icons.warning_amber_rounded, 'Avisos'),
    (Icons.thermostat_rounded, 'Sensores'),
    (Icons.history_rounded, 'Historial'),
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
          margin: const EdgeInsets.fromLTRB(14, 6, 14, 10),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [BoxShadow(color: AppColors.green.withValues(alpha: 0.18), blurRadius: 18, offset: const Offset(0, 6))],
          ),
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
                          gradient: sel ? kDegradadoMarca : null,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                          Icon(_tabs[i].$1, color: sel ? Colors.white : AppColors.textMuted, size: 26),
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
