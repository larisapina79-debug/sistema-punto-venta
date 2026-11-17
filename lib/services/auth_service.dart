import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user_model.dart';
class Session {
  static UserModel? user;
}
class UsuarioDesactivadoException implements Exception {
  @override
  String toString() =>
      'Usuario desactivado. Comunícate con el administrador.';
}
class AuthService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  static const String authEmailDomain = 'login.example.com';
  static String normalizarUsuario(String username) =>
      username.trim().toLowerCase();
  static String userHash(String username) {
    return sha256
        .convert(utf8.encode(normalizarUsuario(username)))
        .toString()
        .substring(0, 40);
  }
  static String internalEmail(String username) =>
      'u-${userHash(username)}@$authEmailDomain';
  static String newUserDocId(String username) =>
      'u-${userHash(username)}';

  Future<String> _resolveLoginEmail(String username) async {
    final normalized = normalizarUsuario(username);
    if (normalized.isEmpty) return '';
    return internalEmail(normalized);
  }

  Future<UserModel?> _loadProfile(
    User current, {
    String? username,
  }) async {
    final normalizedUsername = username == null
        ? null
        : normalizarUsuario(username);
    final ids = <String>{
      if (normalizedUsername != null &&
          normalizedUsername.isNotEmpty)
        newUserDocId(normalizedUsername),
      current.uid,
    };
    for (final id in ids) {
      final doc = await _db.collection('users').doc(id).get();
      if (!doc.exists) continue;
      final user = UserModel.fromDoc(doc);
      if (user.authUid != current.uid) continue;
      if (!user.statusUser) {
        throw UsuarioDesactivadoException();
      }
      if (user.mustChangePassword) {
        throw StateError(
          'Debes actualizar tu contraseña antes de continuar.',
        );
      }
      if (normalizedUsername != null &&
          normalizarUsuario(user.userName) != normalizedUsername) {
        return null;
      }
      return user;
    }
    return null;
  }

  Future<UserModel?> login(
    String userName,
    String password,
  ) async {
    final username = normalizarUsuario(userName);
    if (username.isEmpty || password.isEmpty) {
      return null;
    }
    try {
      final email = await _resolveLoginEmail(username);
      if (email.isEmpty) return null;
      final result = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      final current = result.user;
      if (current == null) return null;
      final user = await _loadProfile(
        current,
        username: username,
      );
      if (user == null) {
        await logout();
        return null;
      }
      Session.user = user;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('user_id', user.idUser);
      return user;
    } on UsuarioDesactivadoException {
      await logout();
      rethrow;
    } on FirebaseAuthException catch (e) {
      debugPrint('Error Firebase Auth: ${e.code}');
      await logout();
      return null;
    } catch (e) {
      debugPrint('Error al iniciar sesión: $e');
      await logout();
      rethrow;
    }
  }

  Future<void> restore() async {
    Session.user = null;
    final current = _auth.currentUser;
    if (current == null) return;
    try {
      UserModel? user;
      final email = current.email ?? '';
      final match = RegExp(
        r'^u-([a-f0-9]{40})@login\.example\.com$',
      ).firstMatch(email);
      if (match != null) {
        final id = 'u-${match.group(1)}';
        final doc = await _db.collection('users').doc(id).get();
        if (doc.exists) {
          final candidate = UserModel.fromDoc(doc);
          if (candidate.authUid == current.uid &&
              candidate.statusUser &&
              !candidate.mustChangePassword) {
            user = candidate;
          }
        }
      }
      user ??= await _loadProfile(current);
      if (user == null) {
        await logout();
        return;
      }
      Session.user = user;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('user_id', user.idUser);
    } catch (e) {
      debugPrint('Error al restaurar sesión: $e');
      await logout();
    }
  }

  Future<void> logout() async {
    try {
      await _auth.signOut();
    } finally {
      Session.user = null;
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('user_id');
    }
  }
  static void validatePassword(String password) {
    if (password.length < 8 ||
        password.length > 128 ||
        !RegExp(r'[A-Z]').hasMatch(password) ||
        !RegExp(r'[a-z]').hasMatch(password) ||
        !RegExp(r'\d').hasMatch(password) ||
        !RegExp(r'[^A-Za-z0-9]').hasMatch(password) ||
        RegExp(r'\s').hasMatch(password)) {
      throw ArgumentError(
        'La contraseña debe tener entre 8 y 128 caracteres, '
        'mayúscula, minúscula, número y símbolo, sin espacios.',
      );
    }
  }

  Future<void> changeOwnPassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    validatePassword(newPassword);
    final current = _auth.currentUser;
    if (current == null || current.email == null) {
      throw StateError('Inicia sesión nuevamente.');
    }
    await current.reauthenticateWithCredential(
      EmailAuthProvider.credential(
        email: current.email!,
        password: currentPassword,
      ),
    );
    await current.updatePassword(newPassword);
  }
  Future<String> createAuthAccount({
    required String userName,
    required String password,
    String? email,
  }) async {
    validatePassword(password);
    FirebaseApp? secondaryApp;
    try {
      secondaryApp = await Firebase.initializeApp(
        name:
            'registration-${DateTime.now().microsecondsSinceEpoch}',
        options: Firebase.app().options,
      );
      final secondaryAuth =
          FirebaseAuth.instanceFor(app: secondaryApp);
      final registrationEmail =
          email != null && email.trim().isNotEmpty
              ? email.trim().toLowerCase()
              : internalEmail(userName);
      final result =
          await secondaryAuth.createUserWithEmailAndPassword(
        email: registrationEmail,
        password: password,
      );
      final uid = result.user?.uid;
      if (uid == null) {
        throw StateError('Firebase no devolvió el UID.');
      }
      return uid;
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

  Future<void> deleteAuthAccount(String uid) async {
    throw UnsupportedError(
      'No se pueden eliminar cuentas ajenas desde Flutter. '
      'Utiliza Firebase Admin SDK.',
    );
  }
}
