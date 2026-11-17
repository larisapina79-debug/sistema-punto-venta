import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import '../models/user_model.dart';
import 'auth_service.dart';
class UsersService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  CollectionReference<Map<String, dynamic>> get _users =>
      _db.collection('users');
  bool get _admin =>
      Session.user?.roleUser.toLowerCase() == 'administrador';
  bool get _supervisor =>
      Session.user?.roleUser.toLowerCase() == 'supervisor';
  List<String> _branchIds(dynamic value) {
    if (value is! List) return [];
    return value
        .map(
          (e) => e is DocumentReference
              ? e.id
              : e.toString().trim(),
        )
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
  }
  bool _sameBranches(List<String> a, List<String> b) {
    final first = a.toSet();
    final second = b.toSet();
    return first.length == second.length &&
        first.containsAll(second);
  }
  List<String> _normalizeBranches(List<String> branchIds) {
    return branchIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
  }
  void _validateRoleBranches(
    String role,
    List<String> branches,
  ) {
    if (!['Administrador', 'Supervisor', 'Empleado']
        .contains(role)) {
      throw ArgumentError('Rol inválido.');
    }
    if (role == 'Empleado' && branches.length != 1) {
      throw ArgumentError(
        'El empleado debe tener exactamente una sucursal.',
      );
    }
    if (role == 'Supervisor' && branches.isEmpty) {
      throw ArgumentError(
        'El supervisor debe tener al menos una sucursal.',
      );
    }
    if (role == 'Administrador' && branches.isNotEmpty) {
      throw ArgumentError(
        'El administrador no necesita sucursales asignadas.',
      );
    }
  }
  Future<void> _verifyActor() async {
    final actor = Session.user;
    final current = FirebaseAuth.instance.currentUser;
    if (actor == null || current == null) {
      throw StateError('Debes iniciar sesión.');
    }
    final doc = await _users.doc(actor.idUser).get();
    if (!doc.exists) {
      throw StateError('No se encontró tu perfil.');
    }
    final data = doc.data()!;
    if (data['authUid'] != current.uid ||
        data['status'] != true ||
        data['mustChangePassword'] == true) {
      throw StateError('Tu sesión no está autorizada.');
    }
    if (data['role'] != actor.roleUser) {
      throw StateError(
        'Tus permisos cambiaron. Inicia sesión nuevamente.',
      );
    }
    final storedBranches = _branchIds(data['branch_ids']);
    if (!_sameBranches(storedBranches, actor.branchIds)) {
      throw StateError(
        'Tus sucursales cambiaron. Inicia sesión nuevamente.',
      );
    }
  }
  Stream<List<UserModel>> getUsers() {
    final actor = Session.user;
    if (actor == null) {
      return Stream.value(<UserModel>[]);
    }
    if (_admin) {
      return _users.snapshots().map(
        (snapshot) =>
            snapshot.docs.map(UserModel.fromDoc).toList(),
      );
    }
    if (_supervisor) {
      final branches = actor.branchIds.toSet().toList();
      if (branches.isEmpty) {
        return Stream.value(<UserModel>[]);
      }
      final streams =
          <Stream<QuerySnapshot<Map<String, dynamic>>>>[];
      for (var i = 0; i < branches.length; i += 30) {
        final end = i + 30 < branches.length
            ? i + 30
            : branches.length;
        streams.add(
          _users
              .where('role', isEqualTo: 'Empleado')
              .where(
                'branch_ids',
                arrayContainsAny: branches.sublist(i, end),
              )
              .snapshots(),
        );
      }
      return _combineUserStreams(streams, branches);
    }
    return _users.doc(actor.idUser).snapshots().map(
      (doc) => doc.exists
          ? <UserModel>[UserModel.fromDoc(doc)]
          : <UserModel>[],
    );
  }
  Stream<List<UserModel>> _combineUserStreams(
    List<Stream<QuerySnapshot<Map<String, dynamic>>>> streams,
    List<String> branches,
  ) async* {
    if (streams.isEmpty) {
      yield <UserModel>[];
      return;
    }
    if (streams.length == 1) {
      yield* streams.first.map(
        (snapshot) => snapshot.docs
            .map(UserModel.fromDoc)
            .where(
              (user) =>
                  user.branchIds.isNotEmpty &&
                  user.branchIds.every(branches.contains),
            )
            .toList(),
      );
      return;
    }
    final snapshots = <int, List<UserModel>>{};
    final controller =
        StreamController<List<UserModel>>();
    final subscriptions = <StreamSubscription<
        QuerySnapshot<Map<String, dynamic>>>>[];
    for (var i = 0; i < streams.length; i++) {
      final index = i;
      subscriptions.add(
        streams[index].listen(
          (snapshot) {
            snapshots[index] = snapshot.docs
                .map(UserModel.fromDoc)
                .where(
                  (user) =>
                      user.branchIds.isNotEmpty &&
                      user.branchIds.every(branches.contains),
                )
                .toList();
            if (snapshots.length == streams.length &&
                !controller.isClosed) {
              final combined = <String, UserModel>{};
              for (final group in snapshots.values) {
                for (final user in group) {
                  combined[user.idUser] = user;
                }
              }
              controller.add(combined.values.toList());
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!controller.isClosed) {
              controller.addError(error, stackTrace);
            }
          },
        ),
      );
    }
    try {
      yield* controller.stream;
    } finally {
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
      await controller.close();
    }
  }
  Future<void> createUser({
    required String name,
    required String lastName,
    required String userName,
    required String email,
    String phoneNumber = '',
    required String password,
    required String role,
    required List<String> branchIds,
  }) async {
    debugPrint('REGISTRO: verificando permisos del usuario actual');
    try {
      await _verifyActor();
    } catch (e) {
      debugPrint('REGISTRO: error al verificar permisos: $e');
      rethrow;
    }
    final actor = Session.user!;
    final current = FirebaseAuth.instance.currentUser!;
    if (!_admin && !_supervisor) {
      throw StateError(
        'No tienes permiso para registrar usuarios.',
      );
    }
    final username = AuthService.normalizarUsuario(userName);
    final correo = email.trim().toLowerCase();
    final telefono = phoneNumber.trim();
    final branches = _normalizeBranches(branchIds);
    if (name.trim().isEmpty || lastName.trim().isEmpty) {
      throw ArgumentError('Ingresa nombre y apellidos.');
    }
    if (!RegExp(r'^[a-z0-9._-]{3,60}$')
        .hasMatch(username)) {
      throw ArgumentError('Nombre de usuario inválido.');
    }
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
        .hasMatch(correo)) {
      throw ArgumentError('Correo electrónico inválido.');
    }
    if (!RegExp(r'^\d{10}$').hasMatch(telefono)) {
      throw ArgumentError(
        'El teléfono debe tener 10 dígitos.',
      );
    }
    AuthService.validatePassword(password);
    _validateRoleBranches(role, branches);
    if (_supervisor) {
      if (role != 'Empleado') {
        throw StateError(
          'El supervisor solo puede registrar empleados.',
        );
      }
      if (!branches.every(actor.branchIds.contains)) {
        throw StateError(
          'Selecciona una sucursal asignada al supervisor.',
        );
      }
    }
    final docId = AuthService.newUserDocId(username);
    final ref = _users.doc(docId);
    debugPrint('REGISTRO: comprobando ID de usuario en Firestore');
    if ((await ref.get()).exists) {
      throw StateError(
        'El nombre de usuario ya existe.',
      );
    }
    debugPrint('REGISTRO: consultando nombres de usuario duplicados');
    final duplicate = await _users
        .where('userName', isEqualTo: username)
        .limit(1)
        .get();
    if (duplicate.docs.isNotEmpty) {
      throw StateError(
        'El nombre de usuario ya está registrado.',
      );
    }
    FirebaseApp? secondaryApp;
    User? createdUser;
    try {
      secondaryApp = await Firebase.initializeApp(
        name:
            'registration-${DateTime.now().microsecondsSinceEpoch}',
        options: Firebase.app().options,
      );
      final secondaryAuth =
          FirebaseAuth.instanceFor(app: secondaryApp);
      debugPrint('REGISTRO: creando cuenta en Firebase Authentication');
      final credential =
          await secondaryAuth.createUserWithEmailAndPassword(
        email: AuthService.internalEmail(username),
        password: password,
      );
      createdUser = credential.user;
      if (createdUser == null) {
        throw StateError(
          'No se pudo crear la cuenta.',
        );
      }
      final branchRefs = branches
          .map((id) => _db.collection('branches').doc(id))
          .toList();
      debugPrint('REGISTRO: intentando guardar users/$docId');
      await ref.set({
        'authUid': createdUser.uid,
        'name': name.trim(),
        'lastName': lastName.trim(),
        'userName': username,
        'email': correo,
        'phone_number': telefono,
        'role': role,
        'status': true,
        'mustChangePassword': false,
        'branch_ids': branches,
        'id_branches': branchRefs,
        'createdAt': FieldValue.serverTimestamp(),
        'createdBy': current.uid,
      });
      debugPrint(
        'Usuario creado en users/$docId',
      );
    } catch (e) {
      debugPrint('ERROR AL REGISTRAR USUARIO: $e');
      if (createdUser != null) {
        try {
          final doc = await ref.get();
          if (!doc.exists) {
            await createdUser.delete();
          }
        } catch (rollbackError) {
          debugPrint(
            'Revisar cuenta incompleta: $rollbackError',
          );
        }
      }
      rethrow;
    } finally {
      if (secondaryApp != null) {
        try {
          await FirebaseAuth.instanceFor(
            app: secondaryApp,
          ).signOut();
        } finally {
          await secondaryApp.delete();
        }
      }
    }
  }
  Future<void> updateUser(
    String idUser,
    Map<String, dynamic> data,
  ) async {
    await _verifyActor();
    final actor = Session.user!;
    final values = Map<String, dynamic>.from(data);
    const protected = {
      'authUid',
      'authEmail',
      'userName',
      'email',
      'password',
      'passwordHash',
      'createdBy',
      'createdAt',
      'mustChangePassword',
    };
    if (values.keys.any(protected.contains)) {
      throw StateError(
        'Intentaste modificar un campo protegido.',
      );
    }
    if (values.isEmpty) return;
    final own = actor.idUser == idUser;
    if (own) {
      if (!{
        'name',
        'lastName',
        'phone_number',
      }.containsAll(values.keys)) {
        throw StateError(
          'Solo puedes modificar tus datos personales.',
        );
      }
    } else if (_supervisor) {
      if (!{
        'name',
        'lastName',
        'phone_number',
        'id_branches',
        'branch_ids',
        'status',
      }.containsAll(values.keys)) {
        throw StateError(
          'El supervisor no puede modificar esos campos.',
        );
      }
      final target = await _users.doc(idUser).get();
      if (!target.exists) {
        throw StateError('El usuario no existe.');
      }
      final targetData = target.data()!;
      if (targetData['role'] != 'Empleado') {
        throw StateError(
          'El supervisor solo puede modificar empleados.',
        );
      }
      final targetBranches =
          _branchIds(targetData['branch_ids']);
      if (targetBranches.length != 1 ||
          !targetBranches.every(actor.branchIds.contains)) {
        throw StateError(
          'El empleado no pertenece a tus sucursales.',
        );
      }
    } else if (_admin) {
      if (!{
        'name',
        'lastName',
        'phone_number',
        'role',
        'id_branches',
        'branch_ids',
        'status',
      }.containsAll(values.keys)) {
        throw StateError(
          'Campos no permitidos.',
        );
      }
    } else {
      throw StateError('No tienes permiso.');
    }
    if (values.containsKey('phone_number')) {
      final phone = '${values['phone_number']}'.trim();
      if (!RegExp(r'^\d{10}$').hasMatch(phone)) {
        throw ArgumentError(
          'El teléfono debe tener 10 dígitos.',
        );
      }
      values['phone_number'] = phone;
    }
    if (values.containsKey('name') &&
        '${values['name']}'.trim().isEmpty) {
      throw ArgumentError('Ingresa el nombre.');
    }
    if (values.containsKey('lastName') &&
        '${values['lastName']}'.trim().isEmpty) {
      throw ArgumentError('Ingresa los apellidos.');
    }
    if (values.containsKey('status') &&
        values['status'] is! bool) {
      throw ArgumentError('Estado inválido.');
    }
    if (values.containsKey('role') &&
        !['Administrador', 'Supervisor', 'Empleado']
            .contains(values['role'])) {
      throw ArgumentError('Rol inválido.');
    }
    if (values.containsKey('id_branches') ||
        values.containsKey('branch_ids')) {
      List<String> branches;
      if (values.containsKey('id_branches')) {
        final raw = values['id_branches'];
        if (raw is! List) {
          throw ArgumentError(
            'Sucursales inválidas.',
          );
        }
        branches = _branchIds(raw);
        if (values.containsKey('branch_ids')) {
          final other =
              _branchIds(values['branch_ids']);
          if (!_sameBranches(branches, other)) {
            throw ArgumentError(
              'Las sucursales seleccionadas no coinciden.',
            );
          }
        }
      } else {
        final raw = values['branch_ids'];
        if (raw is! List) {
          throw ArgumentError(
            'Sucursales inválidas.',
          );
        }
        branches = _branchIds(raw);
      }
      if (_supervisor &&
          !branches.every(actor.branchIds.contains)) {
        throw StateError(
          'No puedes asignar sucursales ajenas.',
        );
      }
      final target = await _users.doc(idUser).get();
      if (!target.exists) {
        throw StateError('El usuario no existe.');
      }
      final targetRole =
          values['role']?.toString() ??
          target.data()!['role'].toString();
      _validateRoleBranches(
        targetRole,
        branches,
      );
      values['branch_ids'] = branches;
      values['id_branches'] = branches
          .map(
            (id) => _db.collection('branches').doc(id),
          )
          .toList();
    } else if (values.containsKey('role')) {
      final target = await _users.doc(idUser).get();
      if (!target.exists) {
        throw StateError('El usuario no existe.');
      }
      final branches =
          _branchIds(target.data()!['branch_ids']);
      _validateRoleBranches(
        values['role'].toString(),
        branches,
      );
    }
    await _users.doc(idUser).update(values);
  }
  Future<void> setStatus(
    String idUser,
    bool status,
  ) async {
    await updateUser(
      idUser,
      {'status': status},
    );
  }
  Future<UserModel?> login(
    String userName,
    String password,
  ) =>
      AuthService().login(userName, password);
  Future<void> updatePassword(
    String idUser,
    String password,
  ) async {
    throw UnsupportedError(
      'El usuario cambia su propia contraseña desde Perfil. '
      'Las contraseñas de terceros se restablecen '
      'mediante la herramienta local de administración.',
    );
  }
  Future<void> updateEmail(
    String idUser,
    String email,
  ) async {
    throw UnsupportedError(
      'El correo de recuperación no se modifica '
      'desde este formulario.',
    );
  }
}
