import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../core/config/routes.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/snackbar_helper.dart';
import '../../../core/utils/validators.dart';
import '../../../models/user_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/app_signature_service.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _isGoogleLoading = false;
  bool _obscurePassword = true;

  @override
  void dispose() { _emailController.dispose(); _passwordController.dispose(); super.dispose(); }

  Future<void> _loginWithEmail() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      final authService = ref.read(authServiceProvider);
      final credential = await authService.signInWithEmail(_emailController.text, _passwordController.text);
      if (credential.user != null) {
        await ref.read(firestoreServiceProvider).updateLastLogin(credential.user!.uid);
        if (mounted) Navigator.pushReplacementNamed(context, AppRoutes.home);
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) SnackbarHelper.showError(context, _getErrorMessage(e.code));
    } catch (e) {
      if (mounted) SnackbarHelper.showError(context, 'An unexpected error occurred. Please try again.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loginWithGoogle() async {
    setState(() => _isGoogleLoading = true);
    try {
      final authService = ref.read(authServiceProvider);
      final credential = await authService.signInWithGoogle();
      final user = credential.user;
      if (user == null) {
        throw FirebaseAuthException(
          code: 'missing-user',
          message: 'Google Sign-In completed but Firebase user was missing.',
        );
      }

      try {
        await _syncSignedInUserProfile(user);
      } catch (_) {
        // Auth is already successful. Firestore/local profile sync failures must
        // not block the user from entering the editor.
      }

      if (!mounted) return;
      Navigator.pushReplacementNamed(context, AppRoutes.home);
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        final msg = e.code == 'google-signin-cancelled'
            ? 'Sign in cancelled'
            : (e.message ?? 'Google Sign-In failed. Add SHA-1/SHA-256 fingerprints to Firebase Console.');
        await _showGoogleSignInDiagnostics(msg);
      }
    } catch (e) {
      if (mounted) {
        await _showGoogleSignInDiagnostics('Google Sign-In failed: $e');
      }
    } finally {
      if (mounted) setState(() => _isGoogleLoading = false);
    }
  }

  Future<void> _syncSignedInUserProfile(User user) async {
    final firestore = ref.read(firestoreServiceProvider);
    final exists = await firestore.userExists(user.uid);
    if (!exists) {
      await firestore.createUser(UserModel(
        uid: user.uid,
        name: user.displayName ?? '',
        email: user.email ?? '',
        profilePhoto: user.photoURL ?? '',
        createdAt: DateTime.now(),
        lastLogin: DateTime.now(),
      ));
    } else {
      await firestore.updateLastLogin(user.uid);
    }
  }

  Future<void> _showGoogleSignInDiagnostics(String message) async {
    final info = await AppSignatureService().getSignatureInfo();
    if (!mounted) return;
    SnackbarHelper.showError(context, message);
    if (info == null) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Google Sign-In diagnostics'),
        content: SingleChildScrollView(
          child: SelectableText(
            '$message\n\n'
            'Installed APK signature:\n'
            '${info.toDiagnosticText()}\n\n'
            'Firebase must contain this exact package and SHA-1/SHA-256.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  String _getErrorMessage(String code) {
    switch (code) {
      case 'user-not-found': return 'No user found with this email';
      case 'wrong-password': return 'Incorrect password';
      case 'invalid-email': return 'Invalid email address';
      case 'user-disabled': return 'This account has been disabled';
      case 'too-many-requests': return 'Too many attempts. Please try again later';
      case 'invalid-credential': return 'Invalid email or password';
      default: return 'Authentication failed. Please try again';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 40),
                Center(
                  child: Container(
                    width: 80, height: 80,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [AppTheme.primaryColor, Color(0xFF8B5CF6)]),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [BoxShadow(color: AppTheme.primaryColor.withValues(alpha: 0.3), blurRadius: 20, offset: const Offset(0, 8))],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Image.asset(AppConstants.logoAsset, fit: BoxFit.cover),
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                const Text('Welcome Back!', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text('Sign in to continue', style: TextStyle(fontSize: 16, color: Colors.grey.shade600), textAlign: TextAlign.center),
                const SizedBox(height: 40),
                TextFormField(controller: _emailController, keyboardType: TextInputType.emailAddress, textInputAction: TextInputAction.next, validator: Validators.validateEmail,
                  decoration: const InputDecoration(labelText: 'Email', hintText: 'Enter your email', prefixIcon: Icon(Icons.email_outlined))),
                const SizedBox(height: 16),
                TextFormField(controller: _passwordController, obscureText: _obscurePassword, textInputAction: TextInputAction.done, validator: Validators.validatePassword, onFieldSubmitted: (_) => _loginWithEmail(),
                  decoration: InputDecoration(labelText: 'Password', hintText: 'Enter your password', prefixIcon: const Icon(Icons.lock_outlined),
                    suffixIcon: IconButton(icon: Icon(_obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined), onPressed: () => setState(() => _obscurePassword = !_obscurePassword)))),
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => Navigator.pushNamed(context, AppRoutes.forgotPassword), child: const Text('Forgot Password?'))),
                const SizedBox(height: 24),
                ElevatedButton(onPressed: _isLoading ? null : _loginWithEmail,
                  child: _isLoading ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Sign In')),
                const SizedBox(height: 16),
                Row(children: [Expanded(child: Divider(color: Colors.grey.shade300)), Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text('OR', style: TextStyle(color: Colors.grey.shade500, fontWeight: FontWeight.w500))), Expanded(child: Divider(color: Colors.grey.shade300))]),
                const SizedBox(height: 16),
                OutlinedButton.icon(onPressed: _isGoogleLoading ? null : _loginWithGoogle,
                  icon: _isGoogleLoading ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.g_mobiledata, size: 24),
                  label: const Text('Continue with Google')),
                const SizedBox(height: 32),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text("Don't have an account? ", style: TextStyle(color: Colors.grey.shade600)),
                  GestureDetector(onTap: () => Navigator.pushNamed(context, AppRoutes.signup), child: const Text('Sign Up', style: TextStyle(color: AppTheme.primaryColor, fontWeight: FontWeight.bold))),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
