import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/auth_service.dart';
import '../core/config.dart';
import '../core/theme.dart';
import 'home_shell.dart';

/// Pantalla de ingreso Offline-First:
///  - Primera vez: "Continuar con Google" (con internet).
///  - Luego: crear un PIN de 6 dígitos (queda solo en este teléfono).
///  - Después: entrar con el PIN, sin internet.
enum _Modo { cargando, google, crearPin, ingresarPin }

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _auth = AuthService.instance;
  final _pinCtrl = TextEditingController();
  final _pin2Ctrl = TextEditingController();

  _Modo _modo = _Modo.cargando;
  SesionUsuario? _sesion;
  bool _trabajando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargarEstado();
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    _pin2Ctrl.dispose();
    super.dispose();
  }

  Future<void> _cargarEstado() async {
    final estado = await _auth.estado();
    final sesion = await _auth.sesionGuardada();
    if (!mounted) return;
    setState(() {
      _sesion = sesion;
      _modo = switch (estado) {
        EstadoAuth.sinCuenta => _Modo.google,
        EstadoAuth.sinPin => _Modo.crearPin,
        EstadoAuth.conPin => _Modo.ingresarPin,
      };
    });
  }

  void _irAHome() {
    final nombre = (_sesion?.nombre.isNotEmpty ?? false)
        ? _sesion!.nombre
        : (_sesion?.email ?? '');
    Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => HomeShell(usuario: nombre)));
  }

  void _limpiarCampos() {
    _pinCtrl.clear();
    _pin2Ctrl.clear();
  }

  // ------------------------------------------------------------- acciones
  Future<void> _continuarConGoogle() async {
    setState(() {
      _trabajando = true;
      _error = null;
    });
    try {
      final sesion = await _auth.iniciarConGoogle();
      if (!mounted) return;
      _limpiarCampos();
      setState(() {
        _sesion = sesion;
        _modo = _Modo.crearPin;
        _trabajando = false;
      });
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.mensaje;
        _trabajando = false;
      });
    }
  }

  Future<void> _guardarPin() async {
    final pin = _pinCtrl.text;
    if (pin.length != 6) {
      setState(() => _error = 'El PIN debe tener 6 números.');
      return;
    }
    if (pin != _pin2Ctrl.text) {
      setState(() => _error = 'Los dos PIN no coinciden.');
      return;
    }
    setState(() {
      _trabajando = true;
      _error = null;
    });
    try {
      await _auth.crearPin(pin);
      if (!mounted) return;
      _irAHome();
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.mensaje;
        _trabajando = false;
      });
    }
  }

  Future<void> _entrarConPin() async {
    if (_pinCtrl.text.length != 6 || _trabajando) return;
    setState(() {
      _trabajando = true;
      _error = null;
    });
    final r = await _auth.validarPin(_pinCtrl.text);
    if (!mounted) return;
    switch (r.estado) {
      case EstadoPin.correcto:
        _irAHome();
      case EstadoPin.incorrecto:
        _limpiarCampos();
        setState(() {
          _trabajando = false;
          _error = r.intentosRestantes == 1
              ? 'PIN incorrecto. Te queda 1 intento.'
              : 'PIN incorrecto. Te quedan ${r.intentosRestantes} intentos.';
        });
      case EstadoPin.bloqueado:
        _limpiarCampos();
        setState(() {
          _sesion = null;
          _modo = _Modo.google;
          _trabajando = false;
          _error =
              'Demasiados intentos. Por seguridad, vuelve a ingresar con Google (necesitas internet).';
        });
      case EstadoPin.expirado:
        await _auth.cerrarCuenta();
        if (!mounted) return;
        _limpiarCampos();
        setState(() {
          _sesion = null;
          _modo = _Modo.google;
          _trabajando = false;
          _error =
              'Pasaron más de ${AppConfig.maxDiasSinGoogle} días desde tu último ingreso con Google. '
              'Vuelve a ingresar con Google (necesitas internet).';
        });
    }
  }

  Future<void> _olvidePin() async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Olvidaste tu PIN?'),
        content: const Text(
            'Se borrará el acceso guardado en este teléfono y tendrás que ingresar de nuevo con Google. '
            'Necesitas internet para hacerlo.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Borrar acceso')),
        ],
      ),
    );
    if (confirmar != true) return;
    await _auth.cerrarCuenta();
    if (!mounted) return;
    _limpiarCampos();
    setState(() {
      _sesion = null;
      _modo = _Modo.google;
      _error = null;
    });
  }

  // ------------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: Column(
            children: [
              _encabezado(),
              const SizedBox(height: 32),
              if (_modo == _Modo.cargando)
                const Padding(
                  padding: EdgeInsets.only(top: 24),
                  child: CircularProgressIndicator(color: AppColors.green),
                )
              else ...[
                ..._contenidoSegunModo(),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!,
                      textAlign: TextAlign.center,
                      style:
                          const TextStyle(color: AppColors.red, fontSize: 13)),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _encabezado() {
    return Column(
      children: [
        // TODO: reemplazar por la ilustración del Figma (assets/images/portada.png)
        Container(
          height: 200,
          width: double.infinity,
          decoration: BoxDecoration(
            color: AppColors.greenSoft,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child:
              const Icon(Icons.agriculture, size: 80, color: AppColors.green),
        ),
        const SizedBox(height: 24),
        const Text('MoncoDairy Sense',
            style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                color: AppColors.green)),
        const SizedBox(height: 4),
        const Text('Monitor de Sensores',
            style: TextStyle(color: AppColors.textMuted, fontSize: 15)),
      ],
    );
  }

  List<Widget> _contenidoSegunModo() {
    switch (_modo) {
      case _Modo.google:
        return [
          const Text('Primer ingreso',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              textAlign: TextAlign.center),
          const SizedBox(height: 6),
          const Text(
            'Inicia sesión con tu cuenta de Google autorizada. '
            'Necesitas internet solo esta vez; después entrarás con un PIN.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textMuted),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: _trabajando ? null : _continuarConGoogle,
            icon: _trabajando
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.account_circle_outlined),
            label: const Text('CONTINUAR CON GOOGLE'),
            style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48)),
          ),
        ];
      case _Modo.crearPin:
        return [
          Text('Hola, ${_sesion?.nombre ?? ''}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              textAlign: TextAlign.center),
          const SizedBox(height: 6),
          const Text(
            'Crea un PIN de 6 números. Lo usarás para entrar, incluso sin internet. '
            'Queda guardado solo en este teléfono.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textMuted),
          ),
          const SizedBox(height: 20),
          _campoPin(_pinCtrl, 'Nuevo PIN de 6 dígitos'),
          const SizedBox(height: 14),
          _campoPin(_pin2Ctrl, 'Repite el PIN'),
          const SizedBox(height: 14),
          _puntos(_pinCtrl.text.length),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: _trabajando ? null : _guardarPin,
            child: _trabajando
                ? _cargandoBlanco()
                : const Text('GUARDAR PIN Y ENTRAR'),
          ),
        ];
      case _Modo.ingresarPin:
        return [
          Text(_sesion?.email ?? '',
              style: const TextStyle(color: AppColors.textMuted),
              textAlign: TextAlign.center),
          const SizedBox(height: 16),
          _campoPin(_pinCtrl, 'PIN de 6 dígitos', alCompletar: _entrarConPin),
          const SizedBox(height: 14),
          _puntos(_pinCtrl.text.length),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: _trabajando ? null : _entrarConPin,
            child: _trabajando ? _cargandoBlanco() : const Text('ENTRAR'),
          ),
          const SizedBox(height: 8),
          TextButton(
              onPressed: _trabajando ? null : _olvidePin,
              child: const Text('Olvidé mi PIN / Usar otra cuenta')),
        ];
      case _Modo.cargando:
        return const [];
    }
  }

  Widget _campoPin(TextEditingController ctrl, String etiqueta,
      {VoidCallback? alCompletar}) {
    return TextField(
      controller: ctrl,
      obscureText: true,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      maxLength: 6,
      onChanged: (v) {
        setState(() => _error = null);
        if (v.length == 6) alCompletar?.call();
      },
      decoration:
          _decoration(etiqueta, Icons.lock_outline).copyWith(counterText: ''),
    );
  }

  Widget _puntos(int llenos) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(6, (i) {
        final lleno = i < llenos;
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 5),
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: lleno ? AppColors.green : Colors.transparent,
            border: Border.all(
                color: lleno ? AppColors.green : AppColors.border, width: 1.5),
          ),
        );
      }),
    );
  }

  Widget _cargandoBlanco() => const SizedBox(
      width: 22,
      height: 22,
      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white));

  InputDecoration _decoration(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      suffixIcon: Icon(icon),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.border)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.border)),
    );
  }
}
