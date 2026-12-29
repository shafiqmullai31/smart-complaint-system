import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Firebase configuration for Android, matching android/app/google-services.json.
/// Run `flutterfire configure` to add web or other platforms.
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

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyCH7tLaA0Zlk1kP7aWuZ5a0XyTmDvhLVOw',
    appId: '1:740107515640:android:41ddcb7ffd689caeb3ad0d',
    messagingSenderId: '740107515640',
    projectId: 'smart-complaints-2d4cc',
    storageBucket: 'smart-complaints-2d4cc.firebasestorage.app',
  );
  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyBCNI_xIDPbfgE_IvWJ5hEZVhaJmBOoEYE',
    appId: '1:740107515640:web:d01a1490b7ed0759b3ad0d',
    messagingSenderId: '740107515640',
    projectId: 'smart-complaints-2d4cc',
    authDomain: 'smart-complaints-2d4cc.firebaseapp.com',
    storageBucket: 'smart-complaints-2d4cc.firebasestorage.app',
    measurementId: 'G-WLP7N2KD3R',
  );
}
