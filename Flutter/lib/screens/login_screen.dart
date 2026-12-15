import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutter/services.dart';
import '../core/auth_service.dart';
import '../core/config.dart';
import '../core/theme.dart';
import '../data/repository.dart';
import '../widgets/common.dart';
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
    EstadoAuth estado;
    SesionUsuario? sesion;
    try {
      estado = await _auth.estado();
      sesion = await _auth.sesionGuardada();
    } catch (_) {
      // Sin almacenamiento seguro disponible: se empieza desde el ingreso con Google.
      estado = EstadoAuth.sinCuenta;
      sesion = null;
    }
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

  Future<void> _irAHome() async {
    // Los datos de los corrales se piden a Django con los tokens que dio el ingreso con Google.
    final guardada = await _auth.sesionGuardada();
    if (guardada != null) {
      Repository.instance.usarSesion(guardada.accessToken, guardada.refreshToken, alRenovar: _auth.guardarTokens);
    }
    if (!mounted) return;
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
      body: SingleChildScrollView(
        child: Column(
          children: [
            _encabezado(),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_modo == _Modo.cargando)
                    const Padding(
                      padding: EdgeInsets.only(top: 24),
                      child: Center(child: CircularProgressIndicator(color: AppColors.green)),
                    )
                  else ...[
                    ..._contenidoSegunModo(),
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
                            Expanded(
                              child: Text(_error!,
                                  style: const TextStyle(color: AppColors.red, fontSize: 15, fontWeight: FontWeight.w700)),
                            ),
                          ]),
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 26),
                  const Center(
                    child: Text('Agrícola Moncopulli S.A.', style: TextStyle(color: AppColors.textMuted, fontSize: 14)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _encabezado() {
    return EncabezadoMarca(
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
    );
  }

  Widget _titulo(String texto, String detalle) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(texto, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.text)),
        const SizedBox(height: 4),
        Text(detalle, style: const TextStyle(fontSize: 15, color: AppColors.textMuted)),
      ]);

  List<Widget> _contenidoSegunModo() {
    switch (_modo) {
      case _Modo.google:
        return [
          _titulo('Primer ingreso',
              'Inicia sesión con tu cuenta de Google autorizada. Necesitas internet solo esta vez; después entrarás con un PIN.'),
          const SizedBox(height: 22),
          OutlinedButton.icon(
            onPressed: _trabajando ? null : _continuarConGoogle,
            icon: _trabajando
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const FaIcon(FontAwesomeIcons.google, size: 20),
            label: const Text('Continuar con Google'),
          ),
        ];
      case _Modo.crearPin:
        return [
          _titulo('Hola, ${_sesion?.nombre ?? ''}',
              'Crea un PIN de 6 números. Lo usarás para entrar, incluso sin internet. Queda guardado solo en este teléfono.'),
          const SizedBox(height: 18),
          _campoPin(_pinCtrl, 'Nuevo PIN de 6 dígitos'),
          const SizedBox(height: 14),
          _campoPin(_pin2Ctrl, 'Repite el PIN'),
          const SizedBox(height: 14),
          _puntos(_pinCtrl.text.length),
          const SizedBox(height: 22),
          ElevatedButton(
            onPressed: _trabajando ? null : _guardarPin,
            child: _trabajando ? _cargandoBlanco() : const Text('Guardar PIN y entrar'),
          ),
        ];
      case _Modo.ingresarPin:
        return [
          _titulo('Iniciar sesión', _sesion?.email ?? 'Entra con tu PIN de 6 dígitos.'),
          const SizedBox(height: 18),
          _campoPin(_pinCtrl, 'PIN de 6 dígitos', alCompletar: _entrarConPin),
          const SizedBox(height: 14),
          _puntos(_pinCtrl.text.length),
          const SizedBox(height: 22),
          ElevatedButton(
            onPressed: _trabajando ? null : _entrarConPin,
            child: _trabajando ? _cargandoBlanco() : const Text('Entrar'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _trabajando ? null : _olvidePin,
            child: const Text('Olvidé mi PIN / Usar otra cuenta'),
          ),
        ];
      case _Modo.cargando:
        return const [];
    }
  }

  Widget _campoPin(TextEditingController ctrl, String etiqueta, {VoidCallback? alCompletar}) {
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
      decoration: _decoration(etiqueta, FontAwesomeIcons.lock).copyWith(counterText: ''),
    );
  }

  Widget _puntos(int llenos) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(6, (i) {
        final lleno = i < llenos;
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
    );
  }

  Widget _cargandoBlanco() =>
      const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white));

  InputDecoration _decoration(String label, FaIconData icon) {
    final borde = OutlineInputBorder(
        borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.border));
    return InputDecoration(
      labelText: label,
      floatingLabelStyle: const TextStyle(fontSize: 16, color: AppColors.green, fontWeight: FontWeight.w700),
      suffixIcon: SizedBox(width: 52, child: Center(child: FaIcon(icon, size: 20, color: AppColors.textMuted))),
      filled: true,
      fillColor: Colors.white,
      border: borde,
      enabledBorder: borde,
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.green, width: 2)),
    );
  }
}
