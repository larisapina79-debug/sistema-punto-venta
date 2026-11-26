import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/auth_service.dart';
import '../../services/user_services.dart';
import '../../widgets/primary_button.dart';

const Color _green = Color(0xFF0F6B1F);
const Color _borderGrey = Color(0xFFBDBDBD);
const Color _hintGrey = Color(0xFF9E9E9E);
const Color _textDark = Color(0xFF212121);
const Color _teal = Color(0xFF63B7C4);
const Color _red = Color(0xFFF4512A);
const Color _cancel = Color(0xFFFF5722);
class CapitalizarPalabrasFormatter extends TextInputFormatter {
  const CapitalizarPalabrasFormatter();
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final texto = newValue.text.replaceAllMapped(
      RegExp(r'(^|[\s\-])([a-záéíóúüñ])', caseSensitive: false),
      (match) => '${match.group(1)}${match.group(2)!.toUpperCase()}',
    );
    return newValue.copyWith(
      text: texto,
      composing: TextRange.empty,
    );
  }
}

class UserFormScreen extends StatefulWidget {
  const UserFormScreen({super.key});
  @override
  State<UserFormScreen> createState() => _UserFormScreenState();
}


class _UserFormScreenState extends State<UserFormScreen> {
  final _scrollController = ScrollController();
  final _nameCtrl = TextEditingController();
  final _lastNameCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  String? _role;
  Set<String> _branchIds = {};
  bool _rolAbierto = false;
  bool _sucursalAbierta = false;
  bool _loading = false;
  bool _verPassword = false;
  String? _errorMessage;
  String? _successMessage;
  Timer? _messageTimer;
  String get _rolActual =>
      (Session.user?.roleUser ?? '').toString().trim().toLowerCase();
  bool get _esAdministrador => _rolActual == 'administrador';
  bool get _esSupervisor => _rolActual == 'supervisor';
  Set<String> get _sucursalesAsignadas {
    final sucursales = Session.user?.idBranches ?? [];
    return sucursales
        .map((sucursal) => sucursal.id)
        .toSet();
  }

  List<String> get _rolesDisponibles {
    if (_esAdministrador) {
      return ['Administrador', 'Supervisor', 'Empleado'];
    }
    if (_esSupervisor) {
      return ['Empleado'];
    }
    return [];
  }

  @override
  void dispose() {
    _messageTimer?.cancel();
    _scrollController.dispose();
    _nameCtrl.dispose();
    _lastNameCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  void _showMessage(
    String message, {
    required bool success,
    bool autoHide = true,
  }) {
    if (!mounted) return;
    _messageTimer?.cancel();
    setState(() {
      _errorMessage = success ? null : message;
      _successMessage = success ? message : null;
    });
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
    if (!autoHide) return;
    _messageTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() {
        _errorMessage = null;
        _successMessage = null;
      });
    });
  }

  void _showError(String message) {
    _showMessage(message, success: false);
  }

  void _showSuccess(String message, {bool autoHide = true}) {
    _showMessage(
      message,
      success: true,
      autoHide: autoHide,
    );
  }

  void _clearMessages() {
    _messageTimer?.cancel();
    if (_errorMessage != null || _successMessage != null) {
      setState(() {
        _errorMessage = null;
        _successMessage = null;
      });
    }
  }

  Widget _messages() {
    final success = _successMessage != null;
    final message = _successMessage ?? _errorMessage;
    if (message == null) return const SizedBox.shrink();
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 460),
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(
          horizontal: 24,
          vertical: 18,
        ),
        decoration: BoxDecoration(
          color: success
              ? const Color(0xFFE8F5E9)
              : const Color(0xFFFDECEC),
          borderRadius: BorderRadius.circular(17),
          border: Border.all(
            color: success
                ? const Color(0xFFA5D6A7)
                : const Color(0xFFFFAAA5),
          ),
        ),
        child: Row(
          children: [
            Icon(
              success
                  ? Icons.check_circle_outline_rounded
                  : Icons.error_outline_rounded,
              color: success
                  ? const Color(0xFF188038)
                  : const Color(0xFFD11A1A),
              size: 24,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: success
                      ? const Color(0xFF188038)
                      : const Color(0xFFD11A1A),
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

Future<bool> _confirmar() async {
  final nombreCompleto =
      '${_nameCtrl.text.trim()} ${_lastNameCtrl.text.trim()}';
  final ok = await showDialog<bool>(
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
                  Icons.person_add_alt_1_rounded,
                  color: _teal,
                  size: 32,
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Confirmar registro',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: _textDark,
                ),
              ),
              const SizedBox(height: 10),
              Text.rich(
                TextSpan(
                  style: const TextStyle(
                    fontSize: 15,
                    color: _textDark,
                    height: 1.4,
                  ),
                  children: [
                    const TextSpan(
                      text: '¿Estás seguro de que deseas registrar al usuario ',
                    ),
                    TextSpan(
                      text: '"$nombreCompleto"',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextSpan(
                      text: ' con el rol ${_role ?? ''}?',
                    ),
                  ],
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
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _cancel,
                        side: const BorderSide(color: _cancel),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text('Cancelar'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () =>
                          Navigator.of(dialogContext).pop(true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _textDark,
                        backgroundColor: _teal.withValues(alpha: 0.12),
                        side: const BorderSide(color: _teal),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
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
  return ok ?? false;
}

  String? _validar() {
    if (!_esAdministrador && !_esSupervisor) {
      return 'No tienes permisos para registrar usuarios.';
    }
    if (_nameCtrl.text.trim().isEmpty) {
      return 'Ingresa el nombre del usuario.';
    }
    if (_lastNameCtrl.text.trim().isEmpty) {
      return 'Ingresa el apellido del usuario.';
    }
    if (_userCtrl.text.trim().length < 3) {
      return 'El usuario debe tener mínimo 3 caracteres.';
    }
    final username = _userCtrl.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9._-]{3,60}$').hasMatch(username)) {
      return 'Nombre de usuario inválido.';
    }
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
        .hasMatch(_emailCtrl.text.trim())) {
      return 'Ingresa un correo válido.';
    }
    if (!RegExp(r'^\d{10}$').hasMatch(_phoneCtrl.text.trim())) {
      return 'El teléfono debe tener 10 dígitos.';
    }
    final password = _passCtrl.text;
    if (password.length < 8) {
      return 'La contraseña debe tener mínimo 8 caracteres.';
    }
    if (RegExp(r'\s').hasMatch(password)) {
      return 'La contraseña no debe contener espacios.';
    }
    if (!RegExp(r'[a-z]').hasMatch(password) ||
        !RegExp(r'[A-Z]').hasMatch(password)) {
      return 'La contraseña debe incluir mayúscula y minúscula.';
    }
    if (!RegExp(r'[0-9]').hasMatch(password)) {
      return 'La contraseña debe incluir un número.';
    }
    if (!RegExp(r'[^a-zA-Z0-9\s]').hasMatch(password)) {
      return 'La contraseña debe incluir un carácter especial.';
    }
    if (_role == null || !_rolesDisponibles.contains(_role)) {
      return 'Selecciona un rol válido.';
    }
    if (_esSupervisor && _role != 'Empleado') {
      return 'El supervisor solamente puede registrar empleados.';
    }
    if (_role == 'Administrador') {
      return null;
    }
    if (_branchIds.isEmpty) {
      return 'Selecciona una sucursal.';
    }
    if (_role == 'Empleado' && _branchIds.length != 1) {
      return 'El empleado debe tener exactamente una sucursal.';
    }
    if (_esSupervisor &&
        !_sucursalesAsignadas.containsAll(_branchIds)) {
      return 'Solo puedes asignar tus sucursales.';
    }
    return null;
  }
  Future<bool> _correoExiste() async {
    final correo = _emailCtrl.text.trim().toLowerCase();
    final resultado = await FirebaseFirestore.instance
        .collection('users')
        .where('email', isEqualTo: correo)
        .limit(1)
        .get(const GetOptions(source: Source.server));
    return resultado.docs.isNotEmpty;
  }
 Future<void> _guardar() async {
  if (_loading) return;
  _clearMessages();
  final error = _validar();
  if (error != null) {
    _showError(error);
    return;
  }
  setState(() => _loading = true);
  try {
    if (await _correoExiste()) {
      _showError('El correo electrónico ya está registrado.');
      return;
    }
    if (!mounted) return;
    if (!await _confirmar()) return;
    if (!mounted) return;
    await UsersService().createUser(
      name: _nameCtrl.text.trim(),
      lastName: _lastNameCtrl.text.trim(),
      userName: _userCtrl.text.trim().toLowerCase(),
      email: _emailCtrl.text.trim().toLowerCase(),
      phoneNumber: _phoneCtrl.text.trim(),
      password: _passCtrl.text,
      role: _role!,
      branchIds: _role == 'Administrador'
          ? <String>[]
          : _branchIds.toList(),
    );
    if (!mounted) return;
    _showSuccess('Usuario registrado correctamente.');
    await Future.delayed(const Duration(seconds: 2));
    if (!mounted) return;
    Navigator.of(context).pop(true);
  } on FirebaseAuthException catch (e) {
    var mensaje = 'Error al registrar: ${e.code}';
    if (e.code == 'email-already-in-use') {
      mensaje = 'El correo electrónico ya está registrado.';
    } else if (e.code == 'weak-password') {
      mensaje = 'La contraseña debe tener mínimo 8 caracteres.';
    }
    _showError(mensaje);
  } on FirebaseException catch (e) {
    if (e.code == 'permission-denied') {
      _showError('No tienes permisos para verificar el correo.');
    } else {
      _showError('No se pudo completar el registro.');
    }
  } catch (e) {
    debugPrint('Error al registrar usuario: $e');
    _showError('No se pudo registrar el usuario.');
  } finally {
    if (mounted) {
      setState(() => _loading = false);
    }
  }
}

  InputDecoration _deco(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: _hintGrey, fontSize: 14),
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 18,
        vertical: 16,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: _borderGrey),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: _borderGrey),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: _borderGrey),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: _teal, width: 1.6),
      ),
    );
  }

  Widget _campo({
    required String titulo,
    required TextEditingController controller,
    required String hint,
    bool esPassword = false,
    List<TextInputFormatter>? inputFormatters,
    TextCapitalization capitalization = TextCapitalization.none,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: _textDark,
          ),
        ),
        const SizedBox(height: 9),
        TextField(
          controller: controller,
          enabled: !_loading,
          obscureText: esPassword && !_verPassword,
          textCapitalization: capitalization,
          inputFormatters: inputFormatters,
          onChanged: (_) => _clearMessages(),
          style: const TextStyle(fontSize: 15, color: _textDark),
          decoration: _deco(hint).copyWith(
            suffixIcon: esPassword
                ? IconButton(
                    icon: Icon(
                      _verPassword
                          ? Icons.visibility_off
                          : Icons.visibility,
                      color: _teal,
                    ),
                    onPressed: () {
                      setState(() => _verPassword = !_verPassword);
                    },
                  )
                : null,
          ),
        ),
      ],
    );
  }

  Widget _selectorBase({
    required String titulo,
    required String? texto,
    required String placeholder,
    required bool abierto,
    required VoidCallback onToggle,
    required Widget lista,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: _textDark,
          ),
        ),
        const SizedBox(height: 9),
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: _loading ? null : onToggle,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 16,
            ),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(
                color: abierto ? _teal : _borderGrey,
                width: abierto ? 1.6 : 1,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    texto ?? placeholder,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: texto == null ? _hintGrey : _textDark,
                      fontSize: 14,
                    ),
                  ),
                ),
                Icon(
                  abierto
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: abierto ? _teal : _hintGrey,
                ),
              ],
            ),
          ),
        ),
        if (abierto) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFAFCFC),
              border: Border.all(color: _borderGrey),
              borderRadius: BorderRadius.circular(12),
            ),
            child: lista,
          ),
        ],
      ],
    );
  }

  Widget _opcion({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    bool multi = false,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: selected ? _teal : const Color(0xFFE2E8E8),
          width: selected ? 1.5 : 1,
        ),
      ),
      child: ListTile(
        dense: true,
        minLeadingWidth: 0,
        leading: multi
            ? Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? _teal : Colors.white,
                  border: selected
                      ? null
                      : Border.all(
                          color: const Color(0xFFBDBDBD),
                          width: 2.5,
                        ),
                ),
                child: selected
                    ? const Icon(
                        Icons.check_rounded,
                        size: 18,
                        color: Colors.white,
                      )
                    : null,
              )
            : null,
        title: Text(
          label,
          style: const TextStyle(color: _textDark),
        ),
        trailing: multi
            ? null
            : (selected
                ? const Icon(Icons.check_circle_rounded, color: _teal)
                : const Icon(Icons.chevron_right_rounded, color: _hintGrey)),
        onTap: _loading ? null : onTap,
      ),
    );
  }

  Widget _rolField() {
    return _selectorBase(
      titulo: 'Rol',
      texto: _role,
      placeholder: 'Selecciona el rol',
      abierto: _rolAbierto,
      onToggle: () {
        setState(() => _rolAbierto = !_rolAbierto);
      },
      lista: Column(
        children: [
          for (final r in _rolesDisponibles)
            _opcion(
              label: r,
              selected: _role == r,
              onTap: () {
                setState(() {
                  _role = r;
                  _branchIds.clear();
                  _sucursalAbierta = false;
                  _rolAbierto = false;
                });
                _clearMessages();
              },
            ),
        ],
      ),
    );
  }

  Widget _sucursalField() {
    if (_role == null || _role == 'Administrador') {
      return const SizedBox.shrink();
    }
    if (!_esAdministrador && !_esSupervisor) {
      return const SizedBox.shrink();
    }
    final idsPermitidos =
        _esSupervisor ? _sucursalesAsignadas : <String>{};
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('branches')
          .where('branch_status', isEqualTo: true)
          .snapshots(),
      builder: (context, snap) {
        if (snap.hasError) {
          debugPrint('Error branches: ${snap.error}');
          return const Text(
            'No se pudieron cargar las sucursales.',
            style: TextStyle(color: _red),
          );
        }
        if (snap.connectionState == ConnectionState.waiting) {
          return const LinearProgressIndicator(color: _teal);
        }
        final docs = snap.data?.docs ?? [];
        final sucursales = docs.where((doc) {
          if (_esAdministrador) return true;
          return idsPermitidos.contains(doc.id);
        }).toList();
        if (sucursales.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              _esSupervisor
                  ? 'No tienes sucursales activas asignadas.'
                  : 'No hay sucursales registradas.',
              style: const TextStyle(color: _hintGrey),
            ),
          );
        }
        final idsDisponibles = sucursales.map((d) => d.id).toSet();
        if (_branchIds.any((id) => !idsDisponibles.contains(id))) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            setState(() {
              _branchIds.removeWhere(
                (id) => !idsDisponibles.contains(id),
              );
            });
          });
        }
        return _selectorBase(
          titulo: 'Sucursales',
          texto: _branchIds.isEmpty
              ? null
              : '${_branchIds.length} sucursal(es) seleccionada(s)',
          placeholder: _role == 'Empleado'
              ? 'Selecciona una sucursal'
              : 'Selecciona una o varias sucursales',
          abierto: _sucursalAbierta,
          onToggle: () {
            setState(() {
              _sucursalAbierta = !_sucursalAbierta;
            });
          },
          lista: Column(
            children: [
              for (final doc in sucursales)
                _opcion(
                  label:
                      '${(doc.data() as Map<String, dynamic>)['branch_name'] ?? doc.id}',
                  selected: _branchIds.contains(doc.id),
                  multi: _role == 'Supervisor',
                  onTap: () {
                    setState(() {
                      if (_role == 'Empleado') {
                        _branchIds = {doc.id};
                        _sucursalAbierta = false;
                      } else {
                        final nuevo = {..._branchIds};
                        if (!nuevo.add(doc.id)) {
                          nuevo.remove(doc.id);
                        }
                        _branchIds = nuevo;
                      }
                    });
                    _clearMessages();
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _botonVolver() {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: _loading ? null : () => Navigator.of(context).pop(),
        style: TextButton.styleFrom(
          foregroundColor: _teal,
          padding: const EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 6,
          ),
        ),
        icon: const Icon(Icons.arrow_back_rounded, size: 20),
        label: const Text(
          'Regresar',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 700;

    final nombre = _campo(
    titulo: 'Nombre',
    controller: _nameCtrl,
    hint: 'Escribe el nombre',
    capitalization: TextCapitalization.words,
    inputFormatters: const [
      CapitalizarPalabrasFormatter(),
    ],
  );
    final apellido = _campo(
      titulo: 'Apellido',
      controller: _lastNameCtrl,
      hint: 'Escribe los apellidos',
      capitalization: TextCapitalization.words,
      inputFormatters: const [
        CapitalizarPalabrasFormatter(),
      ],
    );
    final usuario = _campo(
      titulo: 'Usuario',
      controller: _userCtrl,
      hint: 'Escribe el usuario (sin espacios)',
      inputFormatters: [
        FilteringTextInputFormatter.deny(RegExp(r'\s')),
      ],
    );
    final pass = _campo(
      titulo: 'Contraseña',
      controller: _passCtrl,
      hint: 'Mínimo 8 caracteres',
      esPassword: true,
      inputFormatters: [
        FilteringTextInputFormatter.deny(RegExp(r'\s')),
      ],
    );
    final correo = _campo(
      titulo: 'Correo electrónico de recuperación',
      controller: _emailCtrl,
      hint: 'Escribe el correo electrónico',
      inputFormatters: [
        FilteringTextInputFormatter.deny(RegExp(r'\s')),
      ],
    );
    final telefono = _campo(
      titulo: 'Teléfono',
      controller: _phoneCtrl,
      hint: 'Escribe los 10 dígitos',
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(10),
      ],
    );
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: EdgeInsets.symmetric(
            horizontal: isMobile ? 20 : 40,
            vertical: 24,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _messages(),
                  _botonVolver(),
                  const SizedBox(height: 12),
                  Text(
                    'Registrar usuario',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: isMobile ? 25 : 32,
                      fontWeight: FontWeight.w600,
                      color: _textDark,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Completa los datos del nuevo usuario',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: Color(0xFF8A8A8A),
                    ),
                  ),
                  const SizedBox(height: 34),
                  if (isMobile) ...[
                    nombre,
                    const SizedBox(height: 20),
                    apellido,
                    const SizedBox(height: 20),
                    usuario,
                    const SizedBox(height: 20),
                    pass,
                    const SizedBox(height: 20),
                    correo,
                    const SizedBox(height: 20),
                    telefono,
                    const SizedBox(height: 20),
                    _rolField(),
                    if (_role != null && _role != 'Administrador') ...[
                      const SizedBox(height: 20),
                      _sucursalField(),
                    ],
                  ] else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              nombre,
                              const SizedBox(height: 25),
                              usuario,
                              const SizedBox(height: 25),
                              correo,
                              const SizedBox(height: 25),
                              _rolField(),
                            ],
                          ),
                        ),
                        const SizedBox(width: 48),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              apellido,
                              const SizedBox(height: 25),
                              pass,
                              const SizedBox(height: 25),
                              telefono,
                              if (_role != null &&
                                  _role != 'Administrador') ...[
                                const SizedBox(height: 25),
                                _sucursalField(),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 36),
                  Center(
                    child: SizedBox(
                      width: isMobile ? double.infinity : 420,
                      height: 52,
                      child: PrimaryButton(
                        text: _loading
                            ? 'Registrando...'
                            : 'Registrar usuario',
                        onPressed: _loading ? null : _guardar,
                      ),
                    ),
                  ),
                  if (_loading) ...[
                    const SizedBox(height: 16),
                    const Center(
                      child: Column(
                        children: [
                          CircularProgressIndicator(color: _green),
                          SizedBox(height: 10),
                          Text(
                            'Guardando usuario, espera un momento...',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
