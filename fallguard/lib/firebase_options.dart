// File generated for canh_bao_te_nga Firebase project.
// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for use with your Firebase apps.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.windows:
        return windows;
      default:
        return web;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyBgwnklFkb_5Do4rnrAZsNak12WJf2r3t8',
    appId: '1:576745029686:web:cc74889d46c7039a5cd897',
    messagingSenderId: '576745029686',
    projectId: 'canh-bao-te-nga-29750',
    authDomain: 'canh-bao-te-nga-29750.firebaseapp.com',
    storageBucket: 'canh-bao-te-nga-29750.firebasestorage.app',
    measurementId: 'G-GLSQZVWN7N',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyB058huTiz5PEp9I8nO8YslgjJVnDnwttc',
    appId: '1:576745029686:android:eb3486abd5ebb8bb5cd897',
    messagingSenderId: '576745029686',
    projectId: 'canh-bao-te-nga-29750',
    storageBucket: 'canh-bao-te-nga-29750.firebasestorage.app',
  );

  static const FirebaseOptions windows = FirebaseOptions(
    apiKey: 'AIzaSyBgwnklFkb_5Do4rnrAZsNak12WJf2r3t8',
    appId: '1:576745029686:web:cc74889d46c7039a5cd897',
    messagingSenderId: '576745029686',
    projectId: 'canh-bao-te-nga-29750',
    authDomain: 'canh-bao-te-nga-29750.firebaseapp.com',
    storageBucket: 'canh-bao-te-nga-29750.firebasestorage.app',
    measurementId: 'G-GLSQZVWN7N',
  );
}
