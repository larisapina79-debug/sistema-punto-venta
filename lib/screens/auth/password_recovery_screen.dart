import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const Color _turquesa = Color(0xFF63D6E2);
const Color _borde = Color(0xFF16B6D0);
const Color _fondo = Color(0xFF06171C);
const Color _textoSecundario = Color(0xFFB9CCD1);

const String _ipPc = '192.168.1.X';
String get _urlRecuperacion {
  final esCelular = !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  return esCelular
      ? 'http://$_ipPc:3000/recuperar'
      : 'http://localhost:3000/recuperar';
}

class PasswordRecoveryScreen extends StatefulWidget {
  const PasswordRecoveryScreen({super.key});

  @override
  State<PasswordRecoveryScreen> createState() =>
      _PasswordRecoveryScreenState();
}

class _PasswordRecoveryScreenState extends State<PasswordRecoveryScreen> {
  final _ctrl = TextEditingController();
  bool _loading = false;
  String? _message;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_loading) return;
    final email = _ctrl.text.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _message = 'Escribe un correo electrónico válido.');
      return;
    }
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      final response = await http.post(
        Uri.parse(_urlRecuperacion),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email}),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Error HTTP ${response.statusCode}');
      }
      if (!mounted) return;
      _ctrl.clear();
      FocusScope.of(context).unfocus();
      setState(() {
        _message = 'Si el correo está registrado, recibirás un enlace '
            'para restablecer tu contraseña.';
      });
    } catch (e) {
      debugPrint('ERROR RECUPERACION: $e');
      if (!mounted) return;
      setState(() {
        _message = 'No se pudo procesar la solicitud. Inténtalo más tarde.';
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: SingleChildScrollView(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 26),
          decoration: BoxDecoration(
            color: _fondo,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: _borde, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 35,
                offset: const Offset(0, 15),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Regresar, alineado arriba a la izquierda.
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _loading ? null : () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: _turquesa,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 40),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.arrow_back_rounded, size: 22),
                  label: const Text(
                    'Regresar',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Center(
                child: Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF073A45),
                    border: Border.all(color: const Color(0xFF087E90), width: 2),
                  ),
                  child: const Icon(
                    Icons.mark_email_unread_outlined,
                    color: _turquesa,
                    size: 46,
                  ),
                ),
              ),
              const SizedBox(height: 22),
              const Text(
                'Recuperar contraseña',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Escribe el correo electrónico asociado a tu '
                'cuenta y te enviaremos un enlace para '
                'restablecer tu contraseña.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _textoSecundario,
                  fontSize: 15,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 28),
              const Padding(
                padding: EdgeInsets.only(left: 4, bottom: 10),
                child: Text(
                  'Correo electrónico',
                  style: TextStyle(
                    color: Color(0xFFD5E6E9),
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              TextField(
                controller: _ctrl,
                enabled: !_loading,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                style: const TextStyle(color: Colors.white, fontSize: 16),
                cursorColor: _turquesa,
                onSubmitted: (_) {
                  if (!_loading) _send();
                },
                decoration: InputDecoration(
                  hintText: 'tu@correo.com',
                  hintStyle: const TextStyle(color: Color(0xFF91A9B1)),
                  prefixIcon: const Icon(
                    Icons.mail_outline_rounded,
                    color: _turquesa,
                    size: 25,
                  ),
                  filled: true,
                  fillColor: const Color(0xFF08262E),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 20,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: const BorderSide(color: _borde, width: 1.5),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: const BorderSide(color: _borde, width: 1.5),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: const BorderSide(color: _turquesa, width: 2),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                height: 54,
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _loading ? null : _send,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: const Color(0xFFC7E8ED),
                    foregroundColor: Colors.black,
                    disabledBackgroundColor: const Color(0xFFC7E8ED),
                    side: const BorderSide(
                      color: Color(0xFF63B7C4),
                      width: 1.5,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 0,
                  ),
                  child: _loading
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Color(0xFF63B7C4),
                          ),
                        )
                      : const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.send_outlined, size: 22, color: Colors.black),
                            SizedBox(width: 12),
                            Text(
                              'Enviar enlace',
                              style: TextStyle(
                                color: Colors.black,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
              if (_message != null) ...[
                const SizedBox(height: 20),
                Text(
                  _message!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: _textoSecundario,
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
