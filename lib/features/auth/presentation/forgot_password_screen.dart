import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/snackbar_helper.dart';
import '../../../core/utils/validators.dart';
import '../../../providers/auth_provider.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});
  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  bool _isLoading = false;
  bool _emailSent = false;

  @override
  void dispose() { _emailController.dispose(); super.dispose(); }

  Future<void> _resetPassword() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      await ref.read(authServiceProvider).resetPassword(_emailController.text);
      if (mounted) { setState(() => _emailSent = true); SnackbarHelper.showSuccess(context, 'Password reset email sent! Check your inbox.'); }
    } on FirebaseAuthException catch (e) {
      if (mounted) SnackbarHelper.showError(context, e.code == 'user-not-found' ? 'No user found with this email' : 'Failed to send reset email');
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
          child: _emailSent ? _buildSuccessView() : _buildFormView(),
        ),
      ),
    );
  }

  Widget _buildFormView() {
    return Form(
      key: _formKey,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 20),
        Center(child: Container(width: 80, height: 80, decoration: BoxDecoration(color: AppTheme.primaryColor.withValues(alpha: 0.1), shape: BoxShape.circle), child: const Icon(Icons.lock_reset_rounded, size: 40, color: AppTheme.primaryColor))),
        const SizedBox(height: 24),
        const Text('Forgot Password?', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Text("Don't worry! Enter your email and we'll send you a reset link.", style: TextStyle(fontSize: 16, color: Colors.grey.shade600, height: 1.5), textAlign: TextAlign.center),
        const SizedBox(height: 40),
        TextFormField(controller: _emailController, keyboardType: TextInputType.emailAddress, textInputAction: TextInputAction.done, validator: Validators.validateEmail, onFieldSubmitted: (_) => _resetPassword(),
          decoration: const InputDecoration(labelText: 'Email', hintText: 'Enter your email', prefixIcon: Icon(Icons.email_outlined))),
        const SizedBox(height: 32),
        ElevatedButton(onPressed: _isLoading ? null : _resetPassword, child: _isLoading ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Send Reset Link')),
      ]),
    );
  }

  Widget _buildSuccessView() {
    return Column(children: [
      const SizedBox(height: 60),
      Container(width: 100, height: 100, decoration: BoxDecoration(color: Colors.green.withValues(alpha: 0.1), shape: BoxShape.circle), child: const Icon(Icons.mark_email_read_rounded, size: 50, color: Colors.green)),
      const SizedBox(height: 24),
      const Text('Email Sent!', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
      const SizedBox(height: 12),
      Text('We\'ve sent a password reset link to\n${_emailController.text}', style: TextStyle(fontSize: 16, color: Colors.grey.shade600, height: 1.5), textAlign: TextAlign.center),
      const SizedBox(height: 40),
      ElevatedButton(onPressed: () => Navigator.pop(context), child: const Text('Back to Login')),
      const SizedBox(height: 16),
      TextButton(onPressed: () => setState(() => _emailSent = false), child: const Text('Didn\'t receive email? Try again')),
    ]);
  }
}
