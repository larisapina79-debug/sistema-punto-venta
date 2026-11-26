import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'firebase_options.dart';
import 'widgets/app_header.dart';
import 'screens/auth/login_screen.dart';
import 'screens/users/users_screen.dart';
import 'services/auth_service.dart';
import 'screens/cash_closures/start_cash_register_screen.dart';
import 'screens/branches/branch_screen.dart';
import 'screens/products/product_screen.dart';
import 'screens/orders/orders_screen.dart';
import 'screens/auth/forced_password_change_screen.dart';
import 'screens/sales/sale_screen.dart';
import 'screens/sales/sale_history_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  const useEmulators = bool.fromEnvironment(
    'USE_FIREBASE_EMULATORS',
    defaultValue: false,
  );
  if (useEmulators) {
    final host = kIsWeb
        ? '127.0.0.1'
        : defaultTargetPlatform == TargetPlatform.android
            ? '10.0.2.2'
            : '127.0.0.1';
    await FirebaseAuth.instance.useAuthEmulator(
      host,
      9099,
    );
    FirebaseFirestore.instance.useFirestoreEmulator(
      host,
      8080,
    );
    FirebaseFunctions.instanceFor(
      region: 'us-central1',
    ).useFunctionsEmulator(
      host,
      5001,
    );
    debugPrint('Firebase conectado a emuladores: $host');
  }
  await FirebaseAppCheck.instance.activate(
    providerWeb: ReCaptchaEnterpriseProvider(
      '6Ld9DxcuAAAAAILudeXFRQ2NUEjrB7zuDLdbjx6H',
    ),
    providerAndroid: kDebugMode
        ? const AndroidDebugProvider()
        : const AndroidPlayIntegrityProvider(),
  );
  await AuthService().restore();
  runApp(const MyApp());
}


Widget protegerRuta(Widget pantalla, {List<String>? roles}) {
  final usuario = Session.user;

  if (usuario == null) {
    return const LoginScreen();
  }

  if (usuario.mustChangePassword) {
    return const ForcedPasswordChangeScreen();
  }

   if (roles != null &&
      !roles.map((r) => r.toLowerCase()).contains(usuario.roleUser.toLowerCase())) {
    return const _SinPermisoScreen();
  }

  return pantalla;
}

class _SinPermisoScreen extends StatelessWidget {
  const _SinPermisoScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('No tienes permiso para ver esta pantalla',
                style: TextStyle(fontSize: 20)),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => Navigator.pushReplacementNamed(context, '/ventas'),
              child: const Text('Volver'),
            ),
          ],
        ),
      ),
    );
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Punto de Venta',
      debugShowCheckedModeBanner: false,
      locale: const Locale('es', 'MX'),
      supportedLocales: const [Locale('es', 'MX'), Locale('es')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      initialRoute: Session.user == null
          ? '/login'
          : Session.user!.mustChangePassword
          ? '/cambio-password-obligatorio'
          : '/login',
      routes:{
      for(final item in navItems) item.route:(_)=>protegerRuta(PlaceholderScreen(title:item.label,route:item.route)),
      '/login':(_)=>const LoginScreen(),
      '/usuarios':(_)=>protegerRuta(const UsersScreen(),
          roles: ['Administrador', 'Supervisor']),
      '/sucursales':(_)=>protegerRuta(const BranchesScreen(),
          roles: ['Administrador', 'Supervisor']),
      '/productos':(_)=>protegerRuta(const ProductScreen()),
      '/start-cash-register':(_)=>protegerRuta(const StartCashRegisterScreen()),
      '/pedidos':(_)=>protegerRuta(const OrdersScreen()),
      '/ventas': (_) => protegerRuta(const SaveScreen(),),
      '/historial-ventas': (_) => protegerRuta(
        const SaleHistoryScreen(),
        roles: ['Administrador', 'Supervisor', 'Empleado'], ),
      '/cambio-password-obligatorio':(_)=>Session.user?.mustChangePassword==true
        ?const ForcedPasswordChangeScreen():const LoginScreen(),
    },
  );
}
}

class PlaceholderScreen extends StatelessWidget {
  final String title;
  final String route;
  const PlaceholderScreen({
    super.key,
    required this.title,
    required this.route,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppHeader(currentRoute: route),
      drawer: AppDrawer(currentRoute: route),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: const TextStyle(fontSize: 28)),
            const SizedBox(height: 12),
            const Text(
              'Firebase conectado correctamente',
              style: TextStyle(fontSize: 20),
            ),
          ],
        ),
      ),
    );
  }
}
