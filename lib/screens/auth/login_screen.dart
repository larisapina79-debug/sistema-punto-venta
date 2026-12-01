import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../services/auth_service.dart';
import 'password_recovery_screen.dart';
import '../../services/cash_closure_service.dart';

const Color _bg = Color(0xFF111A1B);
const Color _greenText = Color.fromARGB(255, 99, 183, 196);
const Color _cardBg = Color(0xFF0D1516);
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}
class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _userCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();
  final FocusNode _passwordFocus = FocusNode();
  bool _loading = false;
  bool _verPassword = false;
  String _mensajeError = '';
  Timer? _mensajeTimer;
  void _mostrarError(String mensaje) {
    _mensajeTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _mensajeError = mensaje;
    });
    if (_bloqueado) return;
    _mensajeTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      setState(() {
        _mensajeError = '';
      });
    });
  }
  void _limpiarError() {
    if (_bloqueado) return;
    _mensajeTimer?.cancel();
    if (!mounted || _mensajeError.isEmpty) return;
    setState(() {
      _mensajeError = '';
    });
  }
  static const int _maxIntentos = 4;
  static const Duration _duracionBloqueo = Duration(minutes: 1);
  Timer? _bloqueoTimer;
  DateTime? _finBloqueo;
  int _segundosRestantes = 0;
  bool get _bloqueado => _segundosRestantes > 0;
  String get _tiempoRestante {
    final minutos = (_segundosRestantes ~/ 60).toString().padLeft(2, '0');
    final segundos = (_segundosRestantes % 60).toString().padLeft(2, '0');
    return '$minutos:$segundos';
  }

  void _iniciarBloqueo() {
    _bloqueoTimer?.cancel();
    _mensajeTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _finBloqueo = DateTime.now().add(_duracionBloqueo);
      _segundosRestantes = _duracionBloqueo.inSeconds;
    });
    _bloqueoTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final restantes = _finBloqueo!.difference(DateTime.now()).inMilliseconds;
      setState(() {
        _segundosRestantes = restantes <= 0 ? 0 : (restantes / 1000).ceil();
        if (_segundosRestantes == 0) {
          _intentosFallidos = 0;
          _ultimoUsuarioFallido = '';
          _mensajeError = '';
          _finBloqueo = null;
          timer.cancel();
        }
      });
    });
  }
  int _intentosFallidos = 0;
  String _ultimoUsuarioFallido = '';
  static const String _mensajeSinAcceso =
      'Superaste los $_maxIntentos intentos permitidos. Intenta nuevamente en 1 minuto.';
  static const String _mensajeUsuarioDesactivado =
      'Tu cuenta está desactivada. Comunícate con el administrador.';
  static const String _mensajeSucursalDesactivada = 'Sucursal desactivada';
  static const String _mensajeCredencialesIncorrectas =
      'Usuario o contraseña incorrecta';
  String _registrarIntentoFallido(String userName) {
    final usuario = userName.trim().toLowerCase();
    if (usuario != _ultimoUsuarioFallido) {
      _ultimoUsuarioFallido = usuario;
      _intentosFallidos = 0;
    }
    _intentosFallidos++;
    if (_intentosFallidos >= _maxIntentos) {
      _iniciarBloqueo();
      return _mensajeSinAcceso;
    }
    return _mensajeCredencialesIncorrectas;
  }
 @override
void dispose() {
  _bloqueoTimer?.cancel();
  _mensajeTimer?.cancel();
  _userCtrl.dispose();
  _passCtrl.dispose();
  _passwordFocus.dispose();
  super.dispose();
}
void _abrirRecuperacion() {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black54,
    builder: (dialogContext) {
      return Dialog(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        clipBehavior: Clip.antiAlias,
        child: const PasswordRecoveryScreen(),
      );
    },
  );
}
  Future<bool> _sucursalActiva(String branchId) async {
    final doc = await FirebaseFirestore.instance
        .collection('branches')
        .doc(branchId)
        .get();
    if (!doc.exists) return false;
    final data = doc.data() ?? <String, dynamic>{};
    for (final key in [
      'status',
      'status_branch',
      'statusBranch',
      'branch_status',
      'active',
      'is_active',
    ]) {
      final value = data[key];
      if (value is bool) return value;
      if (value is String) {
        final text = value.trim().toLowerCase();
        if (['activo', 'activa', 'active', 'true'].contains(text)) {
          return true;
        }
        if ([
          'inactivo',
          'inactiva',
          'inactive',
          'false',
          'desactivado',
          'desactivada'
        ].contains(text)) {
          return false;
        }
      }
    }
    return false;
  }
  Future<void> _cerrarSesion() async {
    try {
      await AuthService().logout();
    } catch (_) {}
  }
 
Future<void> _login() async {
  if (_loading || _bloqueado) return;
  final String userName = _userCtrl.text.trim();
  final String password = _passCtrl.text;
  if (userName.isEmpty || password.isEmpty) {
    _mostrarError('Ingresa tu usuario y contraseña');
    return;
  }
  _mensajeTimer?.cancel();
  setState(() {
    _loading = true;
    _mensajeError = '';
  });
  try {
    final user = await AuthService().login(
      userName,
      password,
    );
    if (!mounted) return;
    if (user == null) {
      _mostrarError(_registrarIntentoFallido(userName));
      return;
    }
    _intentosFallidos = 0;
    _ultimoUsuarioFallido = '';
    if (!user.statusUser) {
      await _cerrarSesion();
      if (!mounted) return;
      _mostrarError(_mensajeUsuarioDesactivado);
      return;
    }
    if (user.mustChangePassword) {
      Navigator.pushNamedAndRemoveUntil(
        context,
        '/cambio-password-obligatorio',
        (route) => false,
      );
      return;
    }
    final rol = user.roleUser.trim().toLowerCase();
    final bool esPrivilegiado =
        rol == 'administrador' || rol == 'supervisor';
    if (user.idBranches.isEmpty && !esPrivilegiado) {
      await _cerrarSesion();
      if (!mounted) return;
      _mostrarError(
        'Tu usuario no tiene una sucursal asignada. '
        'Contacta al administrador.',
      );
      return;
    }
    bool hayDesactivada = false;
    if (rol != 'administrador') {
      for (final ref in user.idBranches) {
        if (!await _sucursalActiva(ref.id)) {
          hayDesactivada = true;
          break;
        }
      }
    }
    if (!mounted) return;
    if (hayDesactivada) {
      await _cerrarSesion();
      if (!mounted) return;
      _mostrarError(_mensajeSucursalDesactivada);
      return;
    }
    if (esPrivilegiado) {
      Navigator.pushNamedAndRemoveUntil(
        context,
        '/historial-ventas',
        (route) => false,
      );
      return;
    }
    final branchId = user.idBranches.first.id;
    final cajaAbierta =
        await CashClosureService().getOpenCashRegister(
      idBranch: branchId,
      idUser: user.idUser,
    );
    if (!mounted) return;
    if (cajaAbierta != null && !cajaAbierta.statusClosing) {
      Navigator.pushNamedAndRemoveUntil(
        context,
        '/ventas',
        (route) => false,
      );
    } else {
      Navigator.pushNamedAndRemoveUntil(
        context,
        '/start-cash-register',
        (route) => false,
      );
    }
  } on UsuarioDesactivadoException {
    await _cerrarSesion();
    if (!mounted) return;
    _mostrarError(_mensajeUsuarioDesactivado);
  } catch (e) {
    if (!mounted) return;
    final texto = e.toString();
    debugPrint('ERROR LOGIN: $texto');
    final credencialesInvalidas =
        texto.contains('wrong-password') ||
        texto.contains('invalid-credential') ||
        texto.contains('user-not-found');
    if (texto.contains('desactivado')) {
      _mostrarError(_mensajeUsuarioDesactivado);
    } else if (texto.contains('too-many-requests')) {
      _iniciarBloqueo();
      _mostrarError('Demasiados intentos. Intenta nuevamente más tarde.');
    } else if (credencialesInvalidas) {
      _mostrarError(_registrarIntentoFallido(userName));
    } else {
      _mostrarError(
        'Ocurrió un error al iniciar sesión: '
        '${texto.replaceFirst('Exception: ', '')}',
      );
    }
 } finally {
  if (mounted) {
    setState(() {
      _loading = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_mensajeError.isNotEmpty) {
        _passwordFocus.requestFocus();
      }
    });
  }
}
}

  Widget _title({
    bool desktop = false,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: RichText(
                text: TextSpan(
                  style: TextStyle(
                    fontSize: desktop ? 46 : 30,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                  children: const [
                    TextSpan(text: 'Punto '),
                    TextSpan(
                      text: 'de Venta',
                      style: TextStyle(color: _greenText),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Tu negocio, más cerca de tus clientes',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white70,
            fontSize: desktop ? 18 : 13,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: desktop ? 320 : 200,
          height: 2,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(2),
            gradient: LinearGradient(
              colors: [
                _greenText,
                _greenText.withValues(alpha: 0.0),
              ],
            ),
          ),
        ),
      ],
    );
  }
  Widget _feature(IconData icon, String line1, String line2) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: _greenText, size: 36),
        const SizedBox(height: 8),
        Text(
          line1,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 15),
        ),
        Text(
          line2,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 15),
        ),
      ],
    );
  }
  Widget _featuresRow() {
    Widget divider() => Container(
          width: 1,
          height: 70,
          margin: const EdgeInsets.symmetric(horizontal: 24),
          color: Colors.white24,
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _feature(Icons.speed_rounded, 'Ventas', 'más rápidas'),
        divider(),
        _feature(Icons.bar_chart_rounded, 'Control total', 'de tu negocio'),
        divider(),
        _feature(Icons.verified_user_outlined, 'Seguro y', 'confiable'),
      ],
    );
  }
  Widget _field(
    String label,
    IconData icon,
    String hint,
    TextEditingController controller, {
    bool obscure = false,
    bool desktop = false,
  }) {
    final double fieldHeight = desktop ? 60.0 : 54.0;
    final double labelSize = desktop ? 18.0 : 16.0;
    final double textSize = desktop ? 17.0 : 15.0;
    final double hintSize = desktop ? 16.0 : 14.0;
    final double iconSize = desktop ? 24.0 : 21.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: _greenText, size: 20),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: Colors.white,
                fontSize: labelSize,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: fieldHeight,
          child: TextField(
            controller: controller,
            focusNode: obscure ? _passwordFocus : null,
            enabled: true,
            readOnly: _loading,
            obscureText: obscure ? !_verPassword : false,
            cursorColor: _greenText,
              onChanged: (_) {
              _limpiarError();
            },
            onSubmitted: (_) {
              if (obscure && !_loading && !_bloqueado) {
                _login();
              }
            },
            style: TextStyle(
              color: Colors.white,
              fontSize: textSize,
            ),
            decoration: InputDecoration(
              prefixIcon: Icon(
                icon,
                color: _greenText,
                size: desktop ? 26 : 21,
              ),
              suffixIcon: obscure
                  ? IconButton(
                      onPressed: () {
                        setState(() {
                          _verPassword = !_verPassword;
                        });
                      },
                      icon: Icon(
                        _verPassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        color: _greenText,
                        size: iconSize,
                      ),
                    )
                  : null,
              hintText: hint,
              hintStyle: TextStyle(
                color: Colors.white38,
                fontSize: hintSize,
              ),
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.04),
              contentPadding: EdgeInsets.symmetric(
                horizontal: desktop ? 20 : 16,
                vertical: 0,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(
                  color: Colors.white24,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(
                  color: _greenText,
                  width: 1.6,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
 Widget _loginButton({bool desktop = false}) {
  const Color turquesa = Color(0xFF63B7C4);
  const Color relleno = Color(0xFFC7E8ED);
  return SizedBox(
    height: 52,
    width: double.infinity,
    child: OutlinedButton(
      onPressed: (_loading || _bloqueado) ? null : _login,
      style: OutlinedButton.styleFrom(
        backgroundColor: relleno,
        foregroundColor: Colors.black,
        disabledBackgroundColor: relleno,
        side: const BorderSide(
          color: turquesa,
          width: 1.5,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        elevation: 0,
      ),
      child: _loading
          ? const SizedBox(
              width: 23,
              height: 23,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: turquesa,
              ),
            )
          : const Text(
              'Iniciar sesión',
              style: TextStyle(
                color: Colors.black,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
    ),
  );
}
  Widget _form({
    bool desktop = false,
  }) {
    final double avatar = desktop ? 80 : 66;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: avatar,
            height: avatar,
            decoration: const BoxDecoration(
              color: _cardBg,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.person,
              color: _greenText,
              size: avatar * 0.58,
            ),
          ),
        ),
        SizedBox(height: desktop ? 16 : 12),
        Text(
          'Bienvenido',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white,
            fontSize: desktop ? 40 : 30,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Inicia sesión para continuar',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white70,
            fontSize: desktop ? 18 : 15,
          ),
        ),
        SizedBox(height: desktop ? 26 : 20),
        if (_mensajeError.isNotEmpty || _bloqueado) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 13,
            ),
            decoration: BoxDecoration(
              color: const Color(0xFF3A1717),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFF8B3A3A),
                width: 1,
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline,
                  color: Color(0xFFFF8A80),
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _bloqueado
                        ? 'Acceso temporalmente bloqueado. Intenta nuevamente en $_tiempoRestante.'
                        : _mensajeError,
                    style: const TextStyle(
                      color: Color(0xFFFFB4AB),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
        _field(
          'Usuario',
          Icons.person,
          'Ingresa tu usuario',
          _userCtrl,
          desktop: desktop,
        ),
        SizedBox(
          height: desktop ? 22 : 16,
        ),
        _field(
          'Contraseña',
          Icons.lock_outline,
          'Ingresa tu contraseña',
          _passCtrl,
          obscure: true,
          desktop: desktop,
        ),
        SizedBox(
          height: desktop ? 26 : 20,
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: _loading ? null : _abrirRecuperacion,
            child: const Text(
              '¿Olvidaste tu contraseña?',
              style: TextStyle(color: _greenText),
            ),
          ),
        ),
        _loginButton(desktop: desktop),
        SizedBox(
          height: desktop ? 24 : 20,
        ),
        Row(
          children: [
            const Expanded(
              child: Divider(color: Colors.white24, height: 1),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(
                'Sistema de Punto de Venta',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: desktop ? 14 : 12,
                ),
              ),
            ),
            const Expanded(
              child: Divider(color: Colors.white24, height: 1),
            ),
          ],
        ),
      ],
    );
  }
  Widget _card({bool desktop = false}) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: desktop ? 40 : 22,
        vertical: desktop ? 34 : 26,
      ),
      decoration: BoxDecoration(
        color: _cardBg.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: _greenText.withValues(alpha: 0.55),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: _greenText.withValues(alpha: 0.18),
            blurRadius: 40,
            spreadRadius: 1,
          ),
        ],
      ),
      child: _form(desktop: desktop),
    );
  }
  Widget _desktopLayout(
    BoxConstraints constraints,
  ) {
    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: 1500,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 80,
              vertical: 40,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _title(desktop: true),
                      const SizedBox(height: 30),
                      _featuresRow(),
                      const SizedBox(height: 30),
                      Image.asset(
                        'assets/logo.png',
                        width: 500,
                        fit: BoxFit.contain,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 80),
                Expanded(
                  child: Align(
                    alignment: Alignment.center,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: 560,
                      ),
                      child: _card(desktop: true),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
  Widget _mobileLayout() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 30,
        ),
        child: Column(
          children: [
            _title(),
            const SizedBox(height: 22),
            Image.asset(
              'assets/logo.png',
              width: 190,
              fit: BoxFit.contain,
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: _featuresRow(),
              ),
            ),
            const SizedBox(height: 24),
            _card(),
          ],
        ),
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(-1, -1),
            radius: 1.4,
            colors: [
              Color(0xFF0E4045),
              Color(0xFF0B1C1E),
              _bg,
            ],
            stops: [0, 0.45, 1],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (
              BuildContext context,
              BoxConstraints constraints,
            ) {
              final bool isWide = constraints.maxWidth >= 800;
              if (isWide) {
                return _desktopLayout(constraints);
              }
              return _mobileLayout();
            },
          ),
        ),
      ),
    );
  }
}
