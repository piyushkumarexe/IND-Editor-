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

class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});
  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;

  @override
  void dispose() { _nameController.dispose(); _emailController.dispose(); _passwordController.dispose(); _confirmPasswordController.dispose(); super.dispose(); }

  Future<void> _signUp() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      final authService = ref.read(authServiceProvider);
      final credential = await authService.signUpWithEmail(_emailController.text, _passwordController.text, _nameController.text.trim());
      if (credential.user != null) {
        await ref.read(firestoreServiceProvider).createUser(UserModel(
          uid: credential.user!.uid, name: _nameController.text.trim(), email: _emailController.text,
          profilePhoto: '', createdAt: DateTime.now(), lastLogin: DateTime.now(),
        ));
        if (mounted) { SnackbarHelper.showSuccess(context, 'Account created!'); Navigator.pushReplacementNamed(context, AppRoutes.home); }
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        String msg = 'Registration failed';
        if (e.code == 'email-already-in-use') {
          msg = 'An account already exists with this email';
        } else if (e.code == 'weak-password') {
          msg = 'Password is too weak';
        }
        SnackbarHelper.showError(context, msg);
      }
    } catch (e) {
      if (mounted) SnackbarHelper.showError(context, 'An unexpected error occurred');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(leading: IconButton(icon: const Icon(Icons.arrow_back_ios_new), onPressed: () => Navigator.pop(context))),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Create Account', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text('Join ${AppConstants.appName} and start creating', style: TextStyle(fontSize: 16, color: Colors.grey.shade600), textAlign: TextAlign.center),
              const SizedBox(height: 40),
              TextFormField(controller: _nameController, textInputAction: TextInputAction.next, validator: Validators.validateName, decoration: const InputDecoration(labelText: 'Full Name', hintText: 'Enter your full name', prefixIcon: Icon(Icons.person_outlined))),
              const SizedBox(height: 16),
              TextFormField(controller: _emailController, keyboardType: TextInputType.emailAddress, textInputAction: TextInputAction.next, validator: Validators.validateEmail, decoration: const InputDecoration(labelText: 'Email', hintText: 'Enter your email', prefixIcon: Icon(Icons.email_outlined))),
              const SizedBox(height: 16),
              TextFormField(controller: _passwordController, obscureText: _obscurePassword, textInputAction: TextInputAction.next, validator: Validators.validatePassword,
                decoration: InputDecoration(labelText: 'Password', hintText: 'Create a password', prefixIcon: const Icon(Icons.lock_outlined), suffixIcon: IconButton(icon: Icon(_obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined), onPressed: () => setState(() => _obscurePassword = !_obscurePassword)))),
              const SizedBox(height: 16),
              TextFormField(controller: _confirmPasswordController, obscureText: _obscureConfirmPassword, textInputAction: TextInputAction.done, validator: (v) => Validators.validateConfirmPassword(v, _passwordController.text), onFieldSubmitted: (_) => _signUp(),
                decoration: InputDecoration(labelText: 'Confirm Password', hintText: 'Confirm your password', prefixIcon: const Icon(Icons.lock_outlined), suffixIcon: IconButton(icon: Icon(_obscureConfirmPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined), onPressed: () => setState(() => _obscureConfirmPassword = !_obscureConfirmPassword)))),
              const SizedBox(height: 32),
              ElevatedButton(onPressed: _isLoading ? null : _signUp, child: _isLoading ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Create Account')),
              const SizedBox(height: 24),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('Already have an account? ', style: TextStyle(color: Colors.grey.shade600)),
                GestureDetector(onTap: () => Navigator.pop(context), child: const Text('Sign In', style: TextStyle(color: AppTheme.primaryColor, fontWeight: FontWeight.bold))),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
