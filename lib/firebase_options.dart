// File generated/replaced by FlutterFire CLI (`flutterfire configure`).
// Do not add hardcoded credentials or API keys here manually.

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Firebase options for supported platforms.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCmsfwtslaaHu3vk_H4CTABqSppKs6U9bg',
    appId: '1:20950719637:web:fa21c810ff4bf2ee5b0f9c',
    messagingSenderId: '20950719637',
    projectId: 'chatconnect-caf73',
    authDomain: 'chatconnect-caf73.firebaseapp.com',
    databaseURL:
        'https://chatconnect-caf73-default-rtdb.asia-southeast1.firebasedatabase.app',
    storageBucket: 'chatconnect-caf73.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyAHbaZBR-jNXAeZMF9ZsslUu3s_0lA75rg',
    appId: '1:20950719637:android:9056acff3ce07db25b0f9c',
    messagingSenderId: '20950719637',
    projectId: 'chatconnect-caf73',
    databaseURL:
        'https://chatconnect-caf73-default-rtdb.asia-southeast1.firebasedatabase.app',
    storageBucket: 'chatconnect-caf73.firebasestorage.app',
  );
}
