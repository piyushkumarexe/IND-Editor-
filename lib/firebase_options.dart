import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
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
    apiKey: 'AIzaSyBaSFkKnHChH6Y57w1KR-aRsQaJ9ZYlp7w',
    appId: '1:572886324075:android:44303d51611a9e0646b22e',
    messagingSenderId: '572886324075',
    projectId: 'capcut-19c29',
    storageBucket: 'capcut-19c29.firebasestorage.app',
  );

  /// OAuth 2.0 web client from android/app/google-services.json.
  ///
  /// GoogleSignIn uses this as serverClientId so Firebase receives an ID token.
  /// The Android OAuth client in google-services.json must contain package
  /// com.example.videoeditor and the release signing SHA-1.
  static const String webClientId =
      '572886324075-q9uvnevfo4u96ue3nq4gfjc6birjaha2.apps.googleusercontent.com';
}
