import 'dart:developer' as developer;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../firebase_options.dart';

class AuthService {
  AuthService()
      : _googleSignIn = GoogleSignIn(
          scopes: const ['email', 'profile'],
          serverClientId: DefaultFirebaseOptions.webClientId,
        );

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final GoogleSignIn _googleSignIn;

  User? get currentUser => _auth.currentUser;
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  Future<UserCredential> signInWithEmail(String email, String password) {
    return _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  }

  Future<UserCredential> signUpWithEmail(
    String email,
    String password,
    String name,
  ) async {
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    await credential.user?.updateDisplayName(name.trim());
    await credential.user?.reload();
    return credential;
  }

  Future<UserCredential> signInWithGoogle() async {
    try {
      _logFirebaseConfiguration();

      // Force account selection and clear stale cached OAuth state. This avoids
      // repeated failures after Firebase/OAuth settings are corrected.
      await _googleSignIn.signOut();

      final googleUser = await _googleSignIn.signIn();
      if (googleUser == null) {
        throw FirebaseAuthException(
          code: 'google-signin-cancelled',
          message: 'Google Sign-In was cancelled.',
        );
      }

      final googleAuth = await googleUser.authentication;
      if (googleAuth.idToken == null && googleAuth.accessToken == null) {
        throw FirebaseAuthException(
          code: 'google-token-missing',
          message:
              'Google did not return an auth token. Verify the Firebase web client ID and Android OAuth client.',
        );
      }

      final credential = GoogleAuthProvider.credential(
        idToken: googleAuth.idToken,
        accessToken: googleAuth.accessToken,
      );
      return _auth.signInWithCredential(credential);
    } on FirebaseAuthException {
      rethrow;
    } on PlatformException catch (error, stackTrace) {
      _log('Google PlatformException', error: error, stackTrace: stackTrace);
      throw FirebaseAuthException(
        code: error.code,
        message: _googlePlatformMessage(error),
      );
    } catch (error, stackTrace) {
      _log('Google Sign-In failed', error: error, stackTrace: stackTrace);
      throw FirebaseAuthException(
        code: 'google-signin-error',
        message: 'Google Sign-In failed. Please try again.',
      );
    }
  }

  Future<void> resetPassword(String email) {
    return _auth.sendPasswordResetEmail(email: email.trim());
  }

  Future<void> updateDisplayName(String name) async {
    await _auth.currentUser?.updateDisplayName(name.trim());
    await _auth.currentUser?.reload();
  }

  Future<void> updateProfilePhoto(String photoUrl) async {
    await _auth.currentUser?.updatePhotoURL(photoUrl);
    await _auth.currentUser?.reload();
  }

  Future<void> signOut() async {
    try {
      await _googleSignIn.signOut();
    } catch (error, stackTrace) {
      _log('Google sign-out cleanup failed', error: error, stackTrace: stackTrace);
    }
    await _auth.signOut();
  }

  String _googlePlatformMessage(PlatformException error) {
    final rawMessage = error.message ?? error.details?.toString() ?? '';
    final combined = '${error.code} $rawMessage'.toLowerCase();

    if (combined.contains('10') || combined.contains('developer_error')) {
      return 'Google Sign-In is not configured correctly for this APK. '
          'Confirm package name com.example.videoeditor and add the signing certificate SHA-1/SHA-256 in Firebase, then download the updated google-services.json.';
    }
    if (combined.contains('network')) {
      return 'Network error while contacting Google. Check your internet connection and try again.';
    }
    return rawMessage.isNotEmpty ? rawMessage : 'Google Sign-In failed.';
  }

  void _logFirebaseConfiguration() {
    _log(
      'Firebase Auth config: project=${DefaultFirebaseOptions.android.projectId}, '
      'appId=${DefaultFirebaseOptions.android.appId}, '
      'webClientId=${DefaultFirebaseOptions.webClientId}',
    );
  }

  void _log(String message, {Object? error, StackTrace? stackTrace}) {
    if (!kDebugMode) return;
    developer.log(
      message,
      name: 'AuthService',
      error: error,
      stackTrace: stackTrace,
    );
  }
}
