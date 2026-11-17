
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../widgets/primary_button.dart';

const Color _green = Color(0xFF0F6B1F);
const Color _borderGrey = Color(0xFFBDBDBD);
const Color _hintGrey = Color(0xFF9E9E9E);
const Color _mutedGrey = Color(0xFF757575);
const Color _textDark = Color(0xFF212121);
const Color _teal = Color(0xFF63B7C4);
const Color _red = Color(0xFFF4512A);

class CapitalizarPalabrasFormatter extends TextInputFormatter {
  const CapitalizarPalabrasFormatter();
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final texto = newValue.text.replaceAllMapped(
      RegExp(r'(^|[\s-])([a-záéíóúüñ])', caseSensitive: false),
      (match) => '${match.group(1)}${match.group(2)!.toUpperCase()}',
    );
    return newValue.copyWith(
      text: texto,
      composing: TextRange.empty,
    );
  }
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _scrollController = ScrollController();
  final _name = TextEditingController();
  final _lastName = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _currentPassword = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmPassword = TextEditingController();
  bool _saving = false;
  bool _loaded = false;
  bool _emailLoaded = false;
  bool _verActual = false;
  bool _verNueva = false;
  bool _verConfirmar = false;
  String? _errorMessage;
  String? _successMessage;
  Timer? _messageTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded && Session.user != null) {
      final user = Session.user!;
      _name.text = user.nameUser;
      _lastName.text = user.lastNameUser;
      _phone.text = user.phoneNumber;
      _loaded = true;
      _loadEmail(user.idUser);
    }
  }

  Future<void> _loadEmail(String userId) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .get();
      if (!mounted) return;
      _email.text = (doc.data()?['email'] ?? '').toString();
      setState(() => _emailLoaded = true);
    } catch (e) {
      if (!mounted) return;
      _showError('No se pudo cargar el correo electrónico: $e');
    }
  }

  @override
  void dispose() {
    _messageTimer?.cancel();
    _scrollController.dispose();
    _name.dispose();
    _lastName.dispose();
    _phone.dispose();
    _email.dispose();
    _currentPassword.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  String _iniciales() {
    final nombre = Session.user?.nameUser.trim() ?? '';
    final apellido = Session.user?.lastNameUser.trim() ?? '';
    if (nombre.isEmpty) return '?';
    var iniciales = nombre.substring(0, 1).toUpperCase();
    if (apellido.isNotEmpty) {
      iniciales += apellido.substring(0, 1).toUpperCase();
    }
    return iniciales;
  }

  void _scrollArriba() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    _messageTimer?.cancel();
    setState(() {
      _errorMessage = message;
      _successMessage = null;
    });
    _scrollArriba();
  }

  void _showSuccess(String message) {
    if (!mounted) return;
    _messageTimer?.cancel();
    setState(() {
      _successMessage = message;
      _errorMessage = null;
    });
    _scrollArriba();
    _messageTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      if (_successMessage == message) {
        setState(() => _successMessage = null);
      }
    });
  }

  void _clearMessages() {
    if (_errorMessage == null && _successMessage == null) return;
    _messageTimer?.cancel();
    setState(() {
      _errorMessage = null;
      _successMessage = null;
    });
  }

  Widget _messages() {
    if (_errorMessage == null && _successMessage == null) {
      return const SizedBox.shrink();
    }
    final error = _errorMessage != null;
    final message = _errorMessage ?? _successMessage!;
    final color = error
        ? const Color(0xFFC62828)
        : const Color(0xFF2E7D32);
    final bg = error
        ? const Color(0xFFFDECEA)
        : const Color(0xFFE8F5E9);
    final border = error
        ? const Color(0xFFF5B5AE)
        : const Color(0xFFA5D6A7);
    return Center(
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 14,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              error
                  ? Icons.error_outline_rounded
                  : Icons.check_circle,
              color: color,
              size: 22,
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                message,
                style: TextStyle(
                  color: color,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  ButtonStyle get _cancelStyle => OutlinedButton.styleFrom(
    foregroundColor: _red,
    backgroundColor: Colors.white,
    side: const BorderSide(color: _red, width: 1.5),
    minimumSize: const Size(0, 48),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    ),
    textStyle: const TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
    ),
  );
  ButtonStyle get _acceptStyle => OutlinedButton.styleFrom(
    foregroundColor: Colors.black,
    backgroundColor: _teal.withValues(alpha: 0.12),
    side: const BorderSide(color: _teal, width: 1.5),
    minimumSize: const Size(0, 48),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    ),
    textStyle: const TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
    ),
  );

  Future<bool> _confirmChanges({required bool password}) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: _teal.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.edit_outlined,
                    color: _teal,
                    size: 32,
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'Confirmar cambios',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: _textDark,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  password
                      ? '¿Estás seguro de que deseas actualizar tu contraseña?'
                      : '¿Estás seguro de que deseas guardar los cambios de tu información personal?',
                  style: const TextStyle(
                    fontSize: 15,
                    color: _textDark,
                    height: 1.4,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () =>
                            Navigator.of(dialogContext).pop(false),
                        style: _cancelStyle,
                        child: const Text('Cancelar'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () =>
                            Navigator.of(dialogContext).pop(true),
                        style: _acceptStyle,
                        child: const Text('Aceptar'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return result == true;
  }

  Future<void> _savePersonal() async {
    if (_saving) return;
    final profile = Session.user;
    if (profile == null ||
        FirebaseAuth.instance.currentUser == null) {
      _showError('Inicia sesión para actualizar tu información.');
      return;
    }
    final nombre = _name.text.trim();
    final apellido = _lastName.text.trim();
    final telefono = _phone.text.trim();
    if (!_emailLoaded) {
      _showError('Espera a que se cargue el correo electrónico.');
      return;
    }
    final email = _email.text.trim().toLowerCase();
    if (nombre.isEmpty) {
      _showError('El nombre es obligatorio.');
      return;
    }
    if (apellido.isEmpty) {
      _showError('El apellido es obligatorio.');
      return;
    }
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      _showError('Ingresa un correo electrónico válido.');
      return;
    }
    if (telefono.isEmpty) {
      _showError('El teléfono es obligatorio.');
      return;
    }
    if (!RegExp(r'^\d{10}$').hasMatch(telefono)) {
      _showError(
        'El teléfono debe contener exactamente 10 dígitos.',
      );
      return;
    }
    final confirmed = await _confirmChanges(password: false);
    if (!confirmed || !mounted) return;
    setState(() => _saving = true);
    try {
      final ref = FirebaseFirestore.instance
          .collection('users')
          .doc(profile.idUser);
      await ref.update({
        'name': nombre,
        'lastName': apellido,
        'phone_number': telefono,
        'email': email,
      });
      final doc = await ref.get();
      Session.user = UserModel.fromDoc(doc);
      _showSuccess('Información personal actualizada.');
    } on FirebaseException catch (e) {
      _showError('No se pudieron guardar los datos: ${e.code}');
    } catch (e) {
      _showError('No se pudieron guardar los datos: $e');
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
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
      if ((b == a + 1 && c == b + 1) ||
          (b == a - 1 && c == b - 1)) {
        return true;
      }
    }
    return false;
  }

  Future<void> _changePassword() async {
    if (_saving) return;
    final actual = _currentPassword.text;
    final nueva = _newPassword.text;
    final confirmar = _confirmPassword.text;
    if (actual.isEmpty) {
      _showError('Escribe tu contraseña actual.');
      return;
    }
    if (nueva.isEmpty) {
      _showError('Escribe tu nueva contraseña.');
      return;
    }
    if (nueva.length < 8) {
      _showError('La contraseña debe tener al menos 8 caracteres.');
      return;
    }
    if (!_passwordValida(nueva)) {
      _showError(
        'La contraseña debe incluir mayúsculas, minúsculas y números, sin espacios.',
      );
      return;
    }
    if (_contieneSecuenciaNumerica(nueva)) {
      _showError(
        'La contraseña no debe contener secuencias de 3 o más números consecutivos, como 123 o 321.',
      );
      return;
    }
    if (nueva == actual) {
      _showError(
        'La nueva contraseña debe ser diferente a la actual.',
      );
      return;
    }
    if (confirmar.isEmpty) {
      _showError('Confirma tu nueva contraseña.');
      return;
    }
    if (nueva != confirmar) {
      _showError('Las contraseñas no coinciden.');
      return;
    }
    final confirmed = await _confirmChanges(password: true);
    if (!confirmed || !mounted) return;
    setState(() => _saving = true);
    try {
      final current = FirebaseAuth.instance.currentUser;
      if (current == null || current.email == null) {
        throw FirebaseAuthException(
          code: 'not-authenticated',
          message: 'Inicia sesión nuevamente.',
        );
      }
      await current.reauthenticateWithCredential(
        EmailAuthProvider.credential(
          email: current.email!,
          password: actual,
        ),
      );
      await current.updatePassword(nueva);
      _currentPassword.clear();
      _newPassword.clear();
      _confirmPassword.clear();
      setState(() {
        _verActual = false;
        _verNueva = false;
        _verConfirmar = false;
      });
      _showSuccess('Contraseña actualizada correctamente.');
    } on FirebaseAuthException catch (e) {
      final msg = switch (e.code) {
        'wrong-password' || 'invalid-credential' =>
          'La contraseña actual es incorrecta.',
        'weak-password' =>
          'La contraseña es demasiado débil.',
        'requires-recent-login' =>
          'Vuelve a iniciar sesión para cambiar tu contraseña.',
        'too-many-requests' =>
          'Demasiados intentos. Intenta más tarde.',
        _ => e.message ?? 'Error: ${e.code}',
      };
      _showError(msg);
    } catch (e) {
      _showError('No se pudo actualizar la contraseña: $e');
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  InputDecoration _deco(
    String hint, {
    Widget? suffixIcon,
    bool enabled = true,
  }) {
    OutlineInputBorder borde(Color color, double width) {
      return OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: color, width: width),
      );
    }
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(
        color: _hintGrey,
        fontSize: 14,
      ),
      filled: true,
      fillColor: enabled
          ? Colors.white
          : const Color(0xFFF7F8F9),
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 16,
      ),
      border: borde(_borderGrey, 1),
      enabledBorder: borde(_borderGrey, 1),
      focusedBorder: borde(_teal, 1.6),
    );
  }

  Widget _campo({
    required String titulo,
    required TextEditingController controller,
    required String hint,
    bool esPassword = false,
    bool visible = false,
    VoidCallback? toggleVisible,
    List<TextInputFormatter>? inputFormatters,
    TextCapitalization capitalization = TextCapitalization.none,
    TextInputType? keyboardType,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: _textDark,
          ),
        ),
        const SizedBox(height: 9),
        TextField(
          controller: controller,
          enabled: !_saving,
          obscureText: esPassword && !visible,
          textCapitalization: capitalization,
          inputFormatters: inputFormatters,
          keyboardType: keyboardType,
          onChanged: (_) => _clearMessages(),
          style: const TextStyle(
            fontSize: 14,
            color: _textDark,
          ),
          decoration: _deco(
            hint,
            enabled: !_saving,
            suffixIcon: esPassword
                ? IconButton(
                    icon: Icon(
                      visible
                          ? Icons.visibility_off
                          : Icons.visibility,
                      color: _teal,
                    ),
                    onPressed: _saving ? null : toggleVisible,
                  )
                : null,
          ),
        ),
      ],
    );
  }

  Widget _formularioPersonal() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _campo(
          titulo: 'Nombre',
          controller: _name,
          hint: 'Escribe tu nombre',
          capitalization: TextCapitalization.words,
          inputFormatters: const [
            CapitalizarPalabrasFormatter(),
          ],
        ),
        const SizedBox(height: 20),
        _campo(
          titulo: 'Apellido',
          controller: _lastName,
          hint: 'Escribe tus apellidos',
          capitalization: TextCapitalization.words,
          inputFormatters: const [
            CapitalizarPalabrasFormatter(),
          ],
        ),
        const SizedBox(height: 20),
        _campo(
          titulo: 'Correo electrónico de recuperación',
          controller: _email,
          hint: 'Escribe tu correo electrónico',
          keyboardType: TextInputType.emailAddress,
          inputFormatters: [
            FilteringTextInputFormatter.deny(RegExp(r'\s')),
          ],
        ),
        const SizedBox(height: 20),
        _campo(
          titulo: 'Teléfono',
          controller: _phone,
          hint: 'Escribe tu teléfono (10 dígitos)',
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(10),
          ],
        ),
      ],
    );
  }

  Widget _formularioPassword() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _campo(
          titulo: 'Contraseña actual',
          controller: _currentPassword,
          hint: 'Escribe tu contraseña actual',
          esPassword: true,
          visible: _verActual,
          toggleVisible: () {
            setState(() => _verActual = !_verActual);
          },
          inputFormatters: [
            FilteringTextInputFormatter.deny(RegExp(r'\s')),
          ],
        ),
        const SizedBox(height: 20),
        _campo(
          titulo: 'Nueva contraseña',
          controller: _newPassword,
          hint: 'Mínimo 8 caracteres',
          esPassword: true,
          visible: _verNueva,
          toggleVisible: () {
            setState(() => _verNueva = !_verNueva);
          },
          inputFormatters: [
            FilteringTextInputFormatter.deny(RegExp(r'\s')),
          ],
        ),
        const SizedBox(height: 20),
        _campo(
          titulo: 'Confirmar contraseña',
          controller: _confirmPassword,
          hint: 'Repite la nueva contraseña',
          esPassword: true,
          visible: _verConfirmar,
          toggleVisible: () {
            setState(() => _verConfirmar = !_verConfirmar);
          },
          inputFormatters: [
            FilteringTextInputFormatter.deny(RegExp(r'\s')),
          ],
        ),
        const SizedBox(height: 14),
        const Text(
          'La contraseña debe tener al menos 8 caracteres, '
          'una mayúscula, una minúscula y un número. '
          'No debe contener secuencias de 3 o más números consecutivos. '
          'Los caracteres especiales son opcionales.',
          style: TextStyle(
            color: _mutedGrey,
            fontSize: 12,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _boton(String texto, VoidCallback? onPressed) {
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: PrimaryButton(
        text: texto,
        onPressed: onPressed,
      ),
    );
  }

  Widget _encabezado(bool isMobile) {
    return Column(
      children: [
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            color: _teal.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: _teal.withValues(alpha: 0.5),
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            _iniciales(),
            style: const TextStyle(
              color: _teal,
              fontWeight: FontWeight.w800,
              fontSize: 28,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Mi perfil',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _textDark,
            fontSize: isMobile ? 25 : 29,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 7),
        const Text(
          'Actualiza tu información personal y mantén segura tu cuenta.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _mutedGrey,
            fontSize: 14,
          ),
        ),
      ],
    );
  }

  Widget _botonVolver() {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: _saving
            ? null
            : () => Navigator.of(context).maybePop(),
        style: TextButton.styleFrom(
          foregroundColor: _teal,
          padding: const EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 6,
          ),
        ),
        icon: const Icon(
          Icons.arrow_back_rounded,
          size: 20,
        ),
        label: const Text(
          'Regresar',
          style: TextStyle(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _tarjetaPerfil({
    required String titulo,
    required String subtitulo,
    required Widget contenido,
  }) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFFE5E7EB),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            titulo,
            style: const TextStyle(
              color: _textDark,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitulo,
            style: const TextStyle(
              color: _mutedGrey,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 25),
          contenido,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = Session.user;
    if (profile == null ||
        FirebaseAuth.instance.currentUser == null) {
      return const Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Text(
            'Inicia sesión para ver tu perfil.',
          ),
        ),
      );
    }
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 850;
    final tarjetaPersonal = _tarjetaPerfil(
      titulo: 'Información personal',
      subtitulo: 'Actualiza tus datos personales',
      contenido: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _formularioPersonal(),
          const SizedBox(height: 28),
          _boton(
            _saving ? 'Guardando...' : 'Guardar información',
            _saving ? null : _savePersonal,
          ),
        ],
      ),
    );
    final tarjetaPassword = _tarjetaPerfil(
      titulo: 'Cambiar contraseña',
      subtitulo: 'Mantén segura tu cuenta',
      contenido: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _formularioPassword(),
          const SizedBox(height: 28),
          _boton(
            _saving ? 'Guardando...' : 'Actualizar contraseña',
            _saving ? null : _changePassword,
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: const Color(0xFFFAFBFC),
      body: SafeArea(
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: EdgeInsets.symmetric(
            horizontal: isMobile ? 18 : 40,
            vertical: 24,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1250),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _messages(),
                  _botonVolver(),
                  const SizedBox(height: 20),
                  _encabezado(isMobile),
                  const SizedBox(height: 38),
                  if (isMobile) ...[
                    tarjetaPersonal,
                    const SizedBox(height: 22),
                    tarjetaPassword,
                  ] else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: tarjetaPersonal),
                        const SizedBox(width: 24),
                        Expanded(child: tarjetaPassword),
                      ],
                    ),
                  if (_saving) ...[
                    const SizedBox(height: 22),
                    const Center(
                      child: Column(
                        children: [
                          CircularProgressIndicator(color: _green),
                          SizedBox(height: 10),
                          Text(
                            'Guardando cambios, espera un momento...',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: _mutedGrey),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 25),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}