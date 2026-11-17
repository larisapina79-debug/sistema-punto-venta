import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/auth_service.dart';
const String _rutaLogin = '/login';
class ForcedPasswordChangeScreen extends StatefulWidget {
  const ForcedPasswordChangeScreen({super.key});
  @override
  State<ForcedPasswordChangeScreen> createState() =>
      _ForcedPasswordChangeScreenState();
}
class _ForcedPasswordChangeScreenState
    extends State<ForcedPasswordChangeScreen> {
  final _scrollController = ScrollController();
  final _temporal = TextEditingController();
  final _nueva = TextEditingController();
  final _confirmar = TextEditingController();
  bool _saving = false;
  bool _verTemporal = false;
  bool _verNueva = false;
  bool _verConfirmar = false;
  bool _passwordActualizada = false;
  String? _errorMessage;
  @override
  void dispose() {
    _scrollController.dispose();
    _temporal.dispose();
    _nueva.dispose();
    _confirmar.dispose();
    super.dispose();
  }
  void _showError(String message) {
    if (!mounted) return;
    setState(() => _errorMessage = message);
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }
  void _clearMessages() {
    if (_errorMessage == null) return;
    setState(() => _errorMessage = null);
  }
  Widget _messages() {
    final message = _errorMessage;
    if (message == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF3C2025),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFC96B75)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: Color(0xFFFFAAB0),
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Color(0xFFFFAAB0),
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
  bool _passwordValida(String value) {
    return RegExp(r'[A-Z]').hasMatch(value) &&
        RegExp(r'[a-z]').hasMatch(value) &&
        RegExp(r'[0-9]').hasMatch(value) &&
        !value.contains(' ');
  }
  bool _contieneSecuenciaNumerica(String value) {
    for (int i = 0; i < value.length - 2; i++) {
      final a = int.tryParse(value[i]);
      final b = int.tryParse(value[i + 1]);
      final c = int.tryParse(value[i + 2]);
      if (a == null || b == null || c == null) continue;
      if ((b == a + 1 && c == b + 1) || (b == a - 1 && c == b - 1)) {
        return true;
      }
    }
    return false;
  }
  String? _validar() {
    final temporal = _temporal.text;
    final nueva = _nueva.text;
    final confirmar = _confirmar.text;
    if (temporal.isEmpty) return 'Escribe la contraseña temporal.';
    if (nueva.isEmpty) return 'Escribe tu nueva contraseña.';
    if (nueva.length < 8) {
      return 'La contraseña debe tener al menos 8 caracteres.';
    }
    if (!_passwordValida(nueva)) {
      return 'La contraseña debe incluir mayúsculas, minúsculas y números, sin espacios.';
    }
    if (_contieneSecuenciaNumerica(nueva)) {
      return 'La contraseña no debe contener secuencias de 3 o más números consecutivos, como 123 o 321.';
    }
    if (nueva == temporal) {
      return 'La nueva contraseña debe ser diferente a la temporal.';
    }
    if (confirmar.isEmpty) return 'Confirma tu nueva contraseña.';
    if (nueva != confirmar) return 'Las contraseñas no coinciden.';
    return null;
  }
  Future<void> _guardar() async {
    if (_saving) return;
    final current = FirebaseAuth.instance.currentUser;
    if (current == null || current.email == null) {
      _showError('Tu sesión expiró. Inicia sesión de nuevo.');
      return;
    }
    if (!_passwordActualizada) {
      final error = _validar();
      if (error != null) {
        _showError(error);
        return;
      }
    }
    setState(() {
      _saving = true;
      _errorMessage = null;
    });
    try {
      if (!_passwordActualizada) {
        await current.reauthenticateWithCredential(
          EmailAuthProvider.credential(
            email: current.email!,
            password: _temporal.text,
          ),
        );
        await current.updatePassword(_nueva.text);
        _passwordActualizada = true;
      }
      await FirebaseFunctions.instance
          .httpsCallable('confirmarCambioPassword')
          .call();
      await AuthService().logout();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Contraseña actualizada. Inicia sesión con tu nueva contraseña.',
          ),
        ),
      );
      Navigator.pushNamedAndRemoveUntil(context, _rutaLogin, (r) => false);
    } on FirebaseAuthException catch (e) {
      final msg = switch (e.code) {
        'wrong-password' ||
        'invalid-credential' =>
          'La contraseña temporal es incorrecta.',
        'weak-password' => 'La contraseña es demasiado débil.',
        'requires-recent-login' =>
          'Tu sesión caducó. Cierra sesión e inicia con la contraseña temporal.',
        'too-many-requests' => 'Demasiados intentos. Intenta más tarde.',
        _ => e.message ?? 'Error: ${e.code}',
      };
      _showError(msg);
    } on FirebaseFunctionsException catch (e) {
      _showError(
        _passwordActualizada
            ? 'Tu contraseña ya se cambió, pero no se pudo confirmar. '
                'Presiona de nuevo para reintentar. '
                '${e.message ?? ''}'
            : (e.message ?? 'No se pudo confirmar el cambio.'),
      );
    } catch (e) {
      _showError('No se pudo actualizar la contraseña: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
  Future<void> _cerrarSesion() async {
    await AuthService().logout();
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, _rutaLogin, (r) => false);
  }
  InputDecoration _deco(String hint, {Widget? suffixIcon}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Color(0xFF91A9B1), fontSize: 14),
      filled: true,
      fillColor: const Color(0xFF08262E),
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 19),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF18B8D0), width: 1.3),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF18B8D0), width: 1.3),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF67DFEA), width: 1.8),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF34727D)),
      ),
    );
  }
  Widget _campo({
    required String titulo,
    required TextEditingController controller,
    required String hint,
    required bool visible,
    required VoidCallback toggleVisible,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 10, bottom: 9),
          child: Text(titulo,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500,
              color: Color(0xFFD5E6E9))),
        ),
        TextField(
          controller: controller,
          enabled: !_saving && !_passwordActualizada,
          obscureText: !visible,
          inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
          onChanged: (_) => _clearMessages(),
          style: const TextStyle(fontSize: 15, color: Colors.white),
          cursorColor: const Color(0xFF65D9E4),
          decoration: _deco(hint,
            suffixIcon: IconButton(
              icon: Icon(visible ? Icons.visibility_off : Icons.visibility,
                color: const Color(0xFF65D9E4)),
              onPressed: _saving ? null : toggleVisible,
            ),
          ),
        ),
      ],
    );
  }
  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF041318),
        body: Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(-0.75, -0.8),
              radius: 1.65,
              colors: [Color(0xFF10535C), Color(0xFF071E24), Color(0xFF031014)],
              stops: [0, 0.48, 1],
            ),
          ),
          child: SafeArea(
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 30),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 660),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(30, 22, 30, 32),
                    decoration: BoxDecoration(
                      color: const Color(0xF008171C),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: const Color(0xFF16B6D0), width: 1.6),
                      boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 36, offset: Offset(0, 18))],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: IconButton(
                            tooltip: 'Volver al inicio de sesión',
                            onPressed: _saving ? null : _cerrarSesion,
                            icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF62D9E5), size: 28),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Center(
                          child: Container(
                            width: 104,
                            height: 104,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0xFF073A45),
                              border: Border.all(color: const Color(0xFF087E90), width: 2),
                            ),
                            child: const Icon(Icons.lock_reset_rounded,
                              size: 53, color: Color(0xFF65D9E4)),
                          ),
                        ),
                        const SizedBox(height: 18),
                        const Text('Cambia tu contraseña',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white, fontSize: 29,
                            fontWeight: FontWeight.w800)),
                        const SizedBox(height: 16),
                        const Text(
                          'Tu administrador te asignó una contraseña temporal. '
                          'Crea una nueva para continuar.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Color(0xFFBBCBD0), fontSize: 15, height: 1.6),
                        ),
                        const SizedBox(height: 28),
                        _messages(),
                        _campo(
                          titulo: 'Contraseña temporal',
                          controller: _temporal,
                          hint: 'La que te dio el administrador',
                          visible: _verTemporal,
                          toggleVisible: () => setState(() => _verTemporal = !_verTemporal),
                        ),
                        const SizedBox(height: 18),
                        _campo(
                          titulo: 'Nueva contraseña',
                          controller: _nueva,
                          hint: 'Mínimo 8 caracteres',
                          visible: _verNueva,
                          toggleVisible: () => setState(() => _verNueva = !_verNueva),
                        ),
                        const SizedBox(height: 18),
                        _campo(
                          titulo: 'Confirmar contraseña',
                          controller: _confirmar,
                          hint: 'Repite la nueva contraseña',
                          visible: _verConfirmar,
                          toggleVisible: () => setState(() => _verConfirmar = !_verConfirmar),
                        ),
                        const SizedBox(height: 15),
                        const Text(
                          'Debe tener al menos 8 caracteres, una mayúscula, '
                          'una minúscula y un número. No uses secuencias de '
                          '3 o más números consecutivos. Los caracteres especiales son opcionales.',
                          style: TextStyle(color: Color(0xFFB5C8CD), fontSize: 12, height: 1.5),
                        ),
                        const SizedBox(height: 25),
                        SizedBox(
                          height: 58,
                          child: ElevatedButton(
                            onPressed: _saving ? null : _guardar,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF65D9E4),
                              foregroundColor: const Color(0xFF031B21),
                              disabledBackgroundColor: const Color(0xFF427982),
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                            ),
                            child: Text(
                              _saving ? 'Guardando...' : (_passwordActualizada
                                  ? 'Reintentar confirmación' : 'Cambiar contraseña'),
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                        if (_saving) ...[
                          const SizedBox(height: 14),
                          const Center(child: CircularProgressIndicator(color: Color(0xFF65D9E4))),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
