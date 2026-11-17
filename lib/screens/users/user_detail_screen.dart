
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/user_services.dart';
import '../../widgets/app_header.dart';
import '../../widgets/save.dart';
import '../../widgets/cancel.dart';

const Color _green = Color(0xFF0F6B1F);
const Color _borderGrey = Color(0xFFBDBDBD);
const Color _teal = Color(0xFF63B7C4);
const Color _textDark = Color(0xFF212121);
const Color _hintGrey = Color(0xFF9E9E9E);
const Color _mutedGrey = Color(0xFF757575);
const Color _cancel = Color(0xFFFF5722);
const Color _disabledFill = Color(0xFFF7F8F9);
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
class UserDetailScreen extends StatefulWidget {
  final String? userId;
  final bool isOwnProfile;
  final bool canEdit;
  const UserDetailScreen({
    super.key,
    this.userId,
    this.isOwnProfile = false,
    this.canEdit = false,
  });
  @override
  State<UserDetailScreen> createState() => _UserDetailScreenState();
}
class _UserDetailScreenState extends State<UserDetailScreen> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController nombreController = TextEditingController();
  final TextEditingController apellidoController = TextEditingController();
  final TextEditingController usuarioController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();
  final TextEditingController correoController = TextEditingController();
  final TextEditingController telefonoController = TextEditingController();
  String _correoOriginal = '';
  String _telefonoOriginal = '';
  String rol = 'Empleado';
  String rolUsuarioActual = '';
  String _nombreOriginal = '';
  String _apellidoOriginal = '';
  String _usuarioOriginal = '';
  String _rolOriginal = 'Empleado';
  List<String> _sucursalesOriginales = [];
  List<String> sucursales = [];
  List<String> todasLasSucursales = [];
  final Map<String, String> _idPorNombre = {};
  Set<String> _idsSucursalesSupervisor = {};
  bool _editando = false;
  bool _cargando = true;
  bool _guardando = false;
  bool _verPassword = false;
  bool _rolAbierto = false;
  bool _sucursalAbierta = false;
  String? _errorMessage;
  String? _successMessage;
  Timer? _messageTimer;
  String? get _id => widget.userId ?? Session.user?.idUser;
  bool get _esPropio => _id == Session.user?.idUser;
  bool get _esAdministrador => rolUsuarioActual == 'administrador';
  bool get _esSupervisor => rolUsuarioActual == 'supervisor';
  bool get _esEmpleadoActual => _rolOriginal.toLowerCase() == 'empleado';
  bool get _bloqueado => !_editando || _guardando;
  bool get _puedeEditarCampos {
    if (_esPropio) return true;
    if (_esAdministrador) return true;
    if (_esSupervisor && _esEmpleadoActual) return true;
    return false;
  }
  bool get _puedeEditarRolYSucursales {
    return _esAdministrador && !_esPropio;
  }
  bool get _mostrarCampoRol {
    return _puedeEditarRolYSucursales;
  }
 bool get _mostrarCampoSucursales {
  if (_esPropio) return false;
  if (rol == 'Administrador') return false;
  if (_esAdministrador) return true;
  if (_esSupervisor && _esEmpleadoActual) return true;
  return false;
}

  ButtonStyle get _cancelStyle => OutlinedButton.styleFrom(
        foregroundColor: _cancel,
        backgroundColor: Colors.white,
        side: const BorderSide(color: _cancel, width: 1.5),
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

  @override
  void initState() {
    super.initState();
    cargarDatosUsuario();
  }

  @override
  void dispose() {
    _messageTimer?.cancel();
    _scrollController.dispose();
    nombreController.dispose();
    apellidoController.dispose();
    usuarioController.dispose();
    passwordController.dispose();
    correoController.dispose();
    telefonoController.dispose();
    super.dispose();
  }

  void _agregarIdSucursal(dynamic valor, Set<String> resultado) {
    if (valor == null) return;
    if (valor is DocumentReference) {
      resultado.add(valor.id);
      return;
    }
    if (valor is String) {
      final id = valor.trim();
      if (id.isNotEmpty) resultado.add(id);
      return;
    }
    if (valor is Iterable) {
      for (final elemento in valor) {
        _agregarIdSucursal(elemento, resultado);
      }
      return;
    }
    if (valor is Map) {
      if (valor['id'] != null) {
        _agregarIdSucursal(valor['id'], resultado);
      }
    }
  }
  Set<String> _obtenerIdsDeUsuario(Map<String, dynamic> datos) {
    final resultado = <String>{};
    _agregarIdSucursal(datos['branch_ids'], resultado);
    _agregarIdSucursal(datos['id_branches'], resultado);
    return resultado;
  }
  Set<String> _obtenerSucursalesDeSesion() {
    final resultado = <String>{};
    _agregarIdSucursal(
      Session.user?.idBranches,
      resultado,
    );
    return resultado;
  }

  Future<void> cargarDatosUsuario() async {
    if (mounted) {
      setState(() => _cargando = true);
    }
    try {
      final db = FirebaseFirestore.instance;
      final usuarioActualId = Session.user?.idUser;
      if (usuarioActualId != null) {
        final docActual =
            await db.collection('users').doc(usuarioActualId).get();
        final datosActuales = docActual.data();
        rolUsuarioActual =
            '${datosActuales?['role'] ?? ''}'.trim().toLowerCase();
      }
      _idsSucursalesSupervisor = _obtenerSucursalesDeSesion();
      final branches = await db.collection('branches').get();
      _idPorNombre.clear();
      todasLasSucursales.clear();
      for (final b in branches.docs) {
        final data = b.data();
        final nombre = '${data['branch_name'] ?? b.id}';
        _idPorNombre[nombre] = b.id;
        if (data['branch_status'] == true) {
          if (_esAdministrador ||
              (_esSupervisor &&
                  _idsSucursalesSupervisor.contains(b.id))) {
            todasLasSucursales.add(nombre);
          }
        }
      }
      final id = _id;
      if (id == null) return;
      final doc = await db.collection('users').doc(id).get();
      final d = doc.data();
      if (d == null) {
        _showError('No se encontró el usuario.');
        return;
      }
      nombreController.text = '${d['name'] ?? ''}';
      apellidoController.text = '${d['lastName'] ?? ''}';
      usuarioController.text = '${d['userName'] ?? ''}';
      correoController.text = '${d['email'] ?? ''}';
      telefonoController.text = '${d['phone_number'] ?? ''}';
      _correoOriginal = correoController.text;
      _telefonoOriginal = telefonoController.text;
      _nombreOriginal = nombreController.text;
      _apellidoOriginal = apellidoController.text;
      _usuarioOriginal = usuarioController.text;
      const roles = ['Administrador', 'Supervisor', 'Empleado'];
      rol = roles.firstWhere(
        (r) => r.toLowerCase() == '${d['role'] ?? ''}'.toLowerCase(),
        orElse: () => 'Empleado',
      );
      _rolOriginal = rol;
      final ids = _obtenerIdsDeUsuario(d);
      sucursales = _idPorNombre.entries
          .where((e) => ids.contains(e.value))
          .map((e) => e.key)
          .toList();
      if (_esSupervisor) {
        sucursales = sucursales.where((nombre) {
          final idSucursal = _idPorNombre[nombre];
          return idSucursal != null &&
              _idsSucursalesSupervisor.contains(idSucursal);
        }).toList();
      }
      _sucursalesOriginales = [...sucursales];
    } catch (e) {
      debugPrint('Error al cargar el usuario: $e');
      _showError('Error al cargar el usuario.');
    } finally {
      if (mounted) {
        setState(() => _cargando = false);
      }
    }
  }

  void _scrollArriba() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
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
    _scrollArriba();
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

  void _showSuccess(String message) {
    _showMessage(message, success: true);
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
    if (message == null) {
      return const SizedBox.shrink();
    }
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

  void _editar() {
    if (!_puedeEditarCampos) {
      _showError('No tienes permisos para editar este usuario.');
      return;
    }
    _clearMessages();
    setState(() {
      _editando = true;
    });
  }

  void _cancelar() {
    _messageTimer?.cancel();
    setState(() {
      nombreController.text = _nombreOriginal;
      apellidoController.text = _apellidoOriginal;
      usuarioController.text = _usuarioOriginal;
      correoController.text = _correoOriginal;
      telefonoController.text = _telefonoOriginal;
      rol = _rolOriginal;
      sucursales = [..._sucursalesOriginales];
      passwordController.clear();
      _verPassword = false;
      _rolAbierto = false;
      _sucursalAbierta = false;
      _editando = false;
      _errorMessage = null;
      _successMessage = null;
    });
  }

  Future<bool> _confirmChanges(String name) async {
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
                Text.rich(
                  TextSpan(
                    style: const TextStyle(
                      fontSize: 15,
                      color: _textDark,
                      height: 1.4,
                    ),
                    children: [
                      const TextSpan(
                        text:
                            '¿Estás seguro de que deseas guardar los cambios del usuario ',
                      ),
                      TextSpan(
                        text: '"$name"',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const TextSpan(text: '?'),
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

  Future<void> _guardar() async {
    if (_guardando || !_editando) return;
    _clearMessages();
    final id = _id;
    if (id == null) {
      _showError('No se encontró el usuario.');
      return;
    }
    final nombre = nombreController.text.trim();
    final apellido = apellidoController.text.trim();
    final telefono = telefonoController.text.trim();
    if (nombre.isEmpty || apellido.isEmpty) {
      _showError('Nombre y apellidos son obligatorios.');
      return;
    }
    if (!RegExp(r'^\d{10}$').hasMatch(telefono)) {
      _showError('El teléfono debe tener 10 dígitos.');
      return;
    }
    if (usuarioController.text.trim() != _usuarioOriginal) {
      _showError('No puedes cambiar el nombre de usuario desde aquí.');
      return;
    }
    if (correoController.text.trim() != _correoOriginal) {
      _showError('El correo de recuperación no se modifica desde aquí.');
      return;
    }
    if (passwordController.text.isNotEmpty) {
      _showError(
        'La contraseña se cambia desde Perfil o mediante la herramienta de administración.',
      );
      return;
    }
    final esPropio = id == Session.user?.idUser;
    final esAdmin = _esAdministrador;
    final esSupervisor = _esSupervisor;
    if (!esPropio && !esAdmin && !esSupervisor) {
      _showError('No tienes permiso para editar este usuario.');
      return;
    }
    if (esPropio &&
        (rol != _rolOriginal ||
            sucursales.toSet().difference(
              _sucursalesOriginales.toSet(),
            ).isNotEmpty ||
            _sucursalesOriginales.toSet().difference(
              sucursales.toSet(),
            ).isNotEmpty)) {
      _showError('No puedes modificar tu propio rol ni tus sucursales.');
      return;
    }
    if (esSupervisor && !esPropio && _rolOriginal != 'Empleado') {
      _showError('El supervisor solamente puede editar empleados.');
      return;
    }
    if (esSupervisor && rol != _rolOriginal) {
      _showError('No tienes permiso para cambiar el rol del usuario.');
      return;
    }
    final puedeCambiarAsignacion = !esPropio && (esAdmin || esSupervisor);
    if (puedeCambiarAsignacion) {
      if (esSupervisor && rol != 'Empleado') {
        _showError('El supervisor solamente puede administrar empleados.');
        return;
      }
      if (rol == 'Empleado' && sucursales.length != 1) {
        _showError('El empleado debe tener exactamente una sucursal.');
        return;
      }
      if (rol == 'Supervisor' && sucursales.isEmpty) {
        _showError('Selecciona al menos una sucursal para el supervisor.');
        return;
      }
      if (esSupervisor) {
        final idsSeleccionados = sucursales
            .map((nombre) => _idPorNombre[nombre])
            .whereType<String>()
            .toSet();
        if (!idsSeleccionados.every(
          (idSucursal) =>
              _idsSucursalesSupervisor.contains(idSucursal),
        )) {
          _showError('Solo puedes asignar tus sucursales.');
          return;
        }
      }
    }
    final confirmed = await _confirmChanges('$nombre $apellido');
    if (!confirmed || !mounted) return;
    setState(() {
      _guardando = true;
      _errorMessage = null;
      _successMessage = null;
    });
    try {
      final db = FirebaseFirestore.instance;
      final data = <String, dynamic>{};
      if (nombre != _nombreOriginal) {
        data['name'] = nombre;
      }
      if (apellido != _apellidoOriginal) {
        data['lastName'] = apellido;
      }
      if (telefono != _telefonoOriginal) {
        data['phone_number'] = telefono;
      }
      if (puedeCambiarAsignacion) {
        if (esAdmin && rol != _rolOriginal) {
          data['role'] = rol;
        }
        final asignacionesCambiaron =
            rol != _rolOriginal ||
                sucursales.toSet().difference(
                  _sucursalesOriginales.toSet(),
                ).isNotEmpty ||
                _sucursalesOriginales.toSet().difference(
                  sucursales.toSet(),
                ).isNotEmpty;
        if (asignacionesCambiaron) {
          final ids = rol == 'Administrador'
              ? <String>[]
              : sucursales
                  .map((nombre) => _idPorNombre[nombre])
                  .whereType<String>()
                  .toSet()
                  .toList();
          data['branch_ids'] = ids;
          data['id_branches'] = ids
              .map((branchId) => db.collection('branches').doc(branchId))
              .toList();
        }
      }
      if (data.isNotEmpty) {
        await UsersService().updateUser(id, data);
      }
      if (esPropio) {
        final doc = await db.collection('users').doc(id).get();
        if (doc.exists) {
          Session.user = UserModel.fromDoc(doc);
        }
      }
      if (!mounted) return;
      _nombreOriginal = nombre;
      _apellidoOriginal = apellido;
      _telefonoOriginal = telefono;
      _rolOriginal = rol;
      _sucursalesOriginales = [...sucursales];
      passwordController.clear();
      setState(() {
        _guardando = false;
        _verPassword = false;
        _rolAbierto = false;
        _sucursalAbierta = false;
        _editando = false;
      });
      _showSuccess('Usuario actualizado correctamente.');
    } catch (e) {
      debugPrint('Error al actualizar usuario: $e');
      _showError('No se pudieron guardar los cambios.');
    } finally {
      if (mounted) {
        setState(() => _guardando = false);
      }
    }
  }

  String _iniciales() {
    final nombre = _nombreOriginal.trim();
    final apellido = _apellidoOriginal.trim();
    if (nombre.isEmpty) return '?';
    var iniciales = nombre.substring(0, 1).toUpperCase();
    if (apellido.isNotEmpty) {
      iniciales += apellido.substring(0, 1).toUpperCase();
    }
    return iniciales;
  }

  String _nombreCompleto() {
    return '$_nombreOriginal $_apellidoOriginal'.trim();
  }

  Widget _encabezado(bool esMovil) {
    final nombre = _nombreCompleto();
    return Column(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed:
                _guardando ? null : () => Navigator.of(context).maybePop(),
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
        ),
        const SizedBox(height: 16),
        Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(
            color: _teal.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _borderGrey),
          ),
          alignment: Alignment.center,
          child: Text(
            _iniciales(),
            style: const TextStyle(
              color: _teal,
              fontWeight: FontWeight.w800,
              fontSize: 30,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          widget.isOwnProfile ? 'Mi perfil' : 'Detalles del usuario',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: _mutedGrey,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          nombre.isEmpty ? 'Usuario' : nombre,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: esMovil ? 25 : 32,
            fontWeight: FontWeight.w600,
            color: _textDark,
          ),
        ),
      ],
    );
  }
  InputDecoration _deco({
    required String hint,
    Widget? suffixIcon,
    bool habilitado = true,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(
        color: _hintGrey,
        fontSize: 14,
      ),
      filled: true,
      fillColor: habilitado ? Colors.white : _disabledFill,
      suffixIcon: suffixIcon,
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
        borderSide: const BorderSide(
          color: _teal,
          width: 1.6,
        ),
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
    final habilitado = !_bloqueado &&
        controller != usuarioController &&
        controller != correoController &&
        controller != passwordController;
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
          enabled: habilitado,
          obscureText: esPassword && !_verPassword,
          textCapitalization: capitalization,
          inputFormatters: inputFormatters,
          onChanged: (_) => _clearMessages(),
          style: const TextStyle(
            fontSize: 15,
            color: _textDark,
          ),
          decoration: _deco(
            hint: hint,
            habilitado: habilitado,
            suffixIcon: esPassword
                ? IconButton(
                    icon: Icon(
                      _verPassword
                          ? Icons.visibility_off
                          : Icons.visibility,
                      color: _teal,
                    ),
                    onPressed: _bloqueado
                        ? null
                        : () {
                            setState(() {
                              _verPassword = !_verPassword;
                            });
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
    required Widget cabecera,
    required bool abierto,
    required bool habilitado,
    required VoidCallback onToggle,
    required Widget lista,
  }) {
    final abiertoReal = abierto && habilitado;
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
          onTap: habilitado ? onToggle : null,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 14,
            ),
            decoration: BoxDecoration(
              color: habilitado ? Colors.white : _disabledFill,
              border: Border.all(
                color: abiertoReal ? _teal : _borderGrey,
                width: abiertoReal ? 1.6 : 1,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(child: cabecera),
                if (habilitado)
                  Icon(
                    abiertoReal
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: abiertoReal ? _teal : _hintGrey,
                  ),
              ],
            ),
          ),
        ),
        if (abiertoReal) ...[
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
                          color: _borderGrey,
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
                ? const Icon(
                    Icons.check_circle_rounded,
                    color: _teal,
                  )
                : const Icon(
                    Icons.chevron_right_rounded,
                    color: _hintGrey,
                  )),
        onTap: onTap,
      ),
    );
  }

  Widget _campoRol() {
    if (!_mostrarCampoRol) {
      return const SizedBox.shrink();
    }
    final habilitado = _editando && !_guardando;
    return _selectorBase(
      titulo: 'Rol',
      abierto: _rolAbierto,
      habilitado: habilitado,
      onToggle: () {
        setState(() {
          _rolAbierto = !_rolAbierto;
        });
      },
      cabecera: Text(
        rol,
        style: const TextStyle(
          color: _textDark,
          fontSize: 14,
        ),
      ),
      lista: Column(
        children: [
          for (final r in const [
            'Administrador',
            'Supervisor',
            'Empleado',
          ])
            _opcion(
              label: r,
              selected: rol == r,
              onTap: () {
                setState(() {
                  rol = r;
                  sucursales = [];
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

  Widget _campoSucursales() {
    if (!_mostrarCampoSucursales) {
      return const SizedBox.shrink();
    }
    final habilitado = _editando &&
        !_guardando &&
        !_esPropio &&
        rol != 'Administrador';
    final nombresDisponibles = todasLasSucursales;
    return _selectorBase(
      titulo: 'Sucursales',
      abierto: _sucursalAbierta,
      habilitado: habilitado,
      onToggle: () {
        setState(() {
          _sucursalAbierta = !_sucursalAbierta;
        });
      },
      cabecera: rol == 'Administrador'
          ? const Text(
              'Acceso a todas las sucursales (sin asignación)',
              style: TextStyle(
                color: _textDark,
                fontSize: 14,
              ),
            )
          : sucursales.isEmpty
              ? const Text(
                  'Sin sucursales asignadas',
                  style: TextStyle(
                    color: _hintGrey,
                    fontSize: 14,
                  ),
                )
              : Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  children: [
                    for (final sucursal in sucursales)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _teal.withValues(alpha: 0.12),
                          border: Border.all(color: _teal),
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Text(
                          sucursal,
                          style: const TextStyle(
                            fontSize: 12,
                            color: _textDark,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                  ],
                ),
      lista: nombresDisponibles.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                _esSupervisor
                    ? 'No tienes sucursales activas asignadas.'
                    : 'No hay sucursales registradas.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: _hintGrey),
              ),
            )
          : Column(
              children: [
                for (final sucursal in nombresDisponibles)
                  _opcion(
                    label: sucursal,
                    multi: true,
                    selected: sucursales.contains(sucursal),
                    onTap: () {
                      setState(() {
                        final nuevas = rol == 'Empleado'
                            ? <String>[]
                            : [...sucursales];
                        if (nuevas.contains(sucursal)) {
                          nuevas.remove(sucursal);
                        } else {
                          nuevas.add(sucursal);
                        }
                        sucursales = nuevas;
                        if (rol == 'Empleado') {
                          _sucursalAbierta = false;
                        }
                      });
                      _clearMessages();
                    },
                  ),
              ],
            ),
    );
  }

  Widget _campoNombre() => _campo(
    titulo: 'Nombre',
    controller: nombreController,
    hint: 'Escribe el nombre',
    capitalization: TextCapitalization.words,
    inputFormatters: const [
      CapitalizarPalabrasFormatter(),
    ],
  );

  Widget _campoApellido() => _campo(
    titulo: 'Apellido',
    controller: apellidoController,
    hint: 'Escribe los apellidos',
    capitalization: TextCapitalization.words,
    inputFormatters: const [
      CapitalizarPalabrasFormatter(),
    ],
  );

  Widget _campoUsuario() => _campo(
        titulo: 'Usuario',
        controller: usuarioController,
        hint: 'Escribe el usuario (sin espacios)',
        inputFormatters: [
          FilteringTextInputFormatter.deny(RegExp(r'\s')),
        ],
      );

  Widget _campoCorreo() => _campo(
        titulo: 'Correo electrónico de recuperación',
        controller: correoController,
        hint: 'Correo electrónico',
      );

  Widget _campoTelefono() => _campo(
        titulo: 'Teléfono',
        controller: telefonoController,
        hint: 'Escribe los 10 dígitos',
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(10),
        ],
      );

  Widget _formularioMovil() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _campoNombre(),
        const SizedBox(height: 20),
        _campoApellido(),
        const SizedBox(height: 20),
        _campoUsuario(),
        const SizedBox(height: 20),
        _campoCorreo(),
        const SizedBox(height: 20),
        _campoTelefono(),
        if (_mostrarCampoRol) ...[
          const SizedBox(height: 20),
          _campoRol(),
        ],
        if (_mostrarCampoSucursales) ...[
          const SizedBox(height: 20),
          _campoSucursales(),
        ],
      ],
    );
  }

  Widget _formularioDesktop() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _campoNombre(),
              const SizedBox(height: 25),
              _campoUsuario(),
              const SizedBox(height: 25),
              _campoCorreo(),
              if (_mostrarCampoRol) ...[
                const SizedBox(height: 25),
                _campoRol(),
              ],
            ],
          ),
        ),
        const SizedBox(width: 48),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _campoApellido(),
              const SizedBox(height: 25),
              _campoTelefono(),
              if (_mostrarCampoSucursales) ...[
                const SizedBox(height: 25),
                _campoSucursales(),
              ],
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final esMovil = MediaQuery.of(context).size.width < 700;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: widget.isOwnProfile
          ? AppHeader(currentRoute: '/perfil')
          : null,
      drawer: widget.isOwnProfile
          ? AppDrawer(currentRoute: '/perfil')
          : null,
      body: SafeArea(
        child: _cargando
            ? const Center(
                child: CircularProgressIndicator(color: _teal),
              )
            : SingleChildScrollView(
                controller: _scrollController,
                padding: EdgeInsets.symmetric(
                  horizontal: esMovil ? 20 : 40,
                  vertical: 24,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1100),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _messages(),
                        _encabezado(esMovil),
                        const SizedBox(height: 34),
                        if (esMovil)
                          _formularioMovil()
                        else
                          _formularioDesktop(),
                        const SizedBox(height: 30),
                        const Divider(
                          color: Color(0xFFEEEEEE),
                          height: 1,
                        ),
                        const SizedBox(height: 24),
                        if (!_editando && _puedeEditarCampos)
                          Center(
                            child: SizedBox(
                              width: esMovil ? double.infinity : 420,
                              height: 52,
                              child: OutlinedButton.icon(
                                onPressed: _editar,
                                icon: const Icon(
                                  Icons.edit_outlined,
                                  size: 19,
                                ),
                                label: const Text('Editar usuario'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: _textDark,
                                  backgroundColor:
                                      const Color(0xFFEAF7F9),
                                  side: const BorderSide(
                                    color: _teal,
                                    width: 1.6,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (_editando) ...[
                          if (_guardando)
                            const Center(
                              child: Padding(
                                padding: EdgeInsets.only(bottom: 16),
                                child: Column(
                                  children: [
                                    CircularProgressIndicator(
                                      color: _green,
                                    ),
                                    SizedBox(height: 10),
                                    Text(
                                      'Guardando cambios, espera un momento...',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: Colors.grey),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          if (esMovil)
                            Column(
                              crossAxisAlignment:
                                  CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  height: 50,
                                  child: GuardarButton(
                                    onPressed: _guardando ? null : _guardar,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                SizedBox(
                                  height: 50,
                                  child: CancelButton(
                                    onPressed: _guardando ? null : _cancelar,
                                  ),
                                ),
                              ],
                            )
                          else
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SizedBox(
                                  width: 200,
                                  height: 50,
                                  child: CancelButton(
                                    onPressed: _guardando ? null : _cancelar,
                                  ),
                                ),
                                const SizedBox(width: 16),
                                SizedBox(
                                  width: 200,
                                  height: 50,
                                  child: GuardarButton(
                                    onPressed: _guardando ? null : _guardar,
                                  ),
                                ),
                              ],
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
