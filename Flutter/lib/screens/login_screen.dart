import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/theme.dart';
import '../data/repository.dart';
import '../widgets/common.dart';
import 'home_shell.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _userCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _userCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final ok = await Repository.instance.login(_userCtrl.text, _pinCtrl.text);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => HomeShell(usuario: _userCtrl.text.trim())));
    } else {
      setState(() {
        _loading = false;
        _error = Repository.instance.ultimoErrorLogin ?? 'Revisa tu correo y que el PIN tenga 6 dígitos.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          children: [
            EncabezadoMarca(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 64),
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  width: double.infinity,
                  child: Column(children: [
                    const SizedBox(height: 36),
                    Container(
                      width: 92,
                      height: 92,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 18, offset: const Offset(0, 8))],
                      ),
                      child: const FaIcon(FontAwesomeIcons.tractor, size: 44, color: AppColors.green),
                    ),
                    const SizedBox(height: 18),
                    Semantics(
                      header: true,
                      child: const Text('MoncoDairy Sense',
                          style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: Colors.white)),
                    ),
                    const SizedBox(height: 4),
                    const Text('Monitor de camas calientes', style: TextStyle(color: Color(0xE6FFFFFF), fontSize: 16)),
                  ]),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Iniciar sesión', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.text)),
                  const SizedBox(height: 4),
                  const Text('Entra con tu correo y tu PIN de 6 dígitos.', style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
                  const SizedBox(height: 18),
                  TextField(
                    controller: _userCtrl,
                    textInputAction: TextInputAction.next,
                    keyboardType: TextInputType.emailAddress,
                    decoration: _decoration('Correo electrónico', FontAwesomeIcons.envelope),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _pinCtrl,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    onChanged: (_) => setState(() {}),
                    decoration: _decoration('PIN de 6 dígitos', FontAwesomeIcons.lock).copyWith(counterText: ''),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(6, (i) {
                      final lleno = i < _pinCtrl.text.length;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        margin: const EdgeInsets.symmetric(horizontal: 5),
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: lleno ? AppColors.green : AppColors.sun.withValues(alpha: 0.45),
                        ),
                      );
                    }),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    Semantics(
                      liveRegion: true,
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: AppColors.redSoft, borderRadius: BorderRadius.circular(14)),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const FaIcon(FontAwesomeIcons.circleExclamation, color: AppColors.red, size: 20),
                          const SizedBox(width: 8),
                          Expanded(child: Text(_error!, style: const TextStyle(color: AppColors.red, fontSize: 15, fontWeight: FontWeight.w700))),
                        ]),
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  ElevatedButton(
                    onPressed: _loading ? null : _entrar,
                    child: _loading
                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Entrar'),
                  ),
                  const SizedBox(height: 26),
                  const Center(child: Text('Agrícola Moncopulli S.A.', style: TextStyle(color: AppColors.textMuted, fontSize: 14))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _decoration(String label, FaIconData icon) {
    final borde = OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.border));
    return InputDecoration(
      labelText: label,
      floatingLabelStyle: const TextStyle(fontSize: 16, color: AppColors.green, fontWeight: FontWeight.w700),
      suffixIcon: SizedBox(width: 52, child: Center(child: FaIcon(icon, size: 20, color: AppColors.textMuted))),
      filled: true,
      fillColor: Colors.white,
      border: borde,
      enabledBorder: borde,
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.green, width: 2)),
    );
  }
}
