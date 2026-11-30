import 'package:flutter/material.dart';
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
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 36),
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  width: double.infinity,
                  child: Column(children: [
                  const SizedBox(height: 28),
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white,
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 18, offset: const Offset(0, 8))],
                    ),
                    child: const Icon(Icons.agriculture, size: 54, color: AppColors.green),
                  ),
                  const SizedBox(height: 16),
                  Semantics(
                    header: true,
                    child: const Text('MoncoDairy Sense',
                        style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: Colors.white)),
                  ),
                  const SizedBox(height: 2),
                  const Text('Monitor de sensores', style: TextStyle(color: Color(0xFFD7EAD8), fontSize: 16)),
                  ]),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
              child: Column(
                children: [
                  TextField(
                    controller: _userCtrl,
                    textInputAction: TextInputAction.next,
                    keyboardType: TextInputType.emailAddress,
                    decoration: _decoration('Correo electrónico', Icons.person_outline),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _pinCtrl,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    onChanged: (_) => setState(() {}),
                    decoration: _decoration('PIN de 6 dígitos', Icons.lock_outline).copyWith(counterText: ''),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(6, (i) {
                      final lleno = i < _pinCtrl.text.length;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        margin: const EdgeInsets.symmetric(horizontal: 5),
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: lleno ? AppColors.green : Colors.transparent,
                          border: Border.all(color: lleno ? AppColors.green : const Color(0xFFB9B39E), width: 1.5),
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
                        decoration: BoxDecoration(color: AppColors.redSoft, borderRadius: BorderRadius.circular(12)),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Icon(Icons.error, color: AppColors.red, size: 22),
                          const SizedBox(width: 8),
                          Expanded(child: Text(_error!, style: const TextStyle(color: AppColors.red, fontSize: 15, fontWeight: FontWeight.w700))),
                        ]),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: _loading ? null : _entrar,
                    child: _loading
                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('ENTRAR'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _decoration(String label, IconData icon) {
    final borde = OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.border));
    return InputDecoration(
      labelText: label,
      floatingLabelStyle: const TextStyle(fontSize: 16, color: AppColors.green, fontWeight: FontWeight.w700),
      suffixIcon: Icon(icon, size: 24),
      filled: true,
      fillColor: Colors.white,
      border: borde,
      enabledBorder: borde,
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.green, width: 2)),
    );
  }
}
