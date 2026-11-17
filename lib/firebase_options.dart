import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for ios - '
          'you can reconfigure this by running the FlutterFire CLI again.',
        );
      case TargetPlatform.macOS:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for macos - '
          'you can reconfigure this by running the FlutterFire CLI again.',
        );
      case TargetPlatform.windows:
        return windows;
      case TargetPlatform.linux:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for linux - '
          'you can reconfigure this by running the FlutterFire CLI again.',
        );
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCZwrkZu8q1Jb7FpqD6qYmuCtq6IQVhTS4',
    appId: '1:681747737425:web:c0e1be1c63d43fb6360170',
    messagingSenderId: '681747737425',
    projectId: 'punto-de-venta-7856d',
    authDomain: 'punto-de-venta-7856d.firebaseapp.com',
    storageBucket: 'punto-de-venta-7856d.firebasestorage.app',
    measurementId: 'G-7W9QXF7XMQ',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBUFhfIGNPAA0QySele_u8NRXe6wFjHK2A',
    appId: '1:681747737425:android:b532d530dbaae3b4360170',
    messagingSenderId: '681747737425',
    projectId: 'punto-de-venta-7856d',
    storageBucket: 'punto-de-venta-7856d.firebasestorage.app',
  );

  static const FirebaseOptions windows = FirebaseOptions(
    apiKey: 'AIzaSyCZwrkZu8q1Jb7FpqD6qYmuCtq6IQVhTS4',
    appId: '1:681747737425:web:1eee93f72be64f3f360170',
    messagingSenderId: '681747737425',
    projectId: 'punto-de-venta-7856d',
    authDomain: 'punto-de-venta-7856d.firebaseapp.com',
    storageBucket: 'punto-de-venta-7856d.firebasestorage.app',
    measurementId: 'G-EN94BH2E8D',
  );
}
