import 'package:flutter/material.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy Policy'), leading: IconButton(icon: const Icon(Icons.arrow_back_ios_new), onPressed: () => Navigator.pop(context))),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Privacy Policy', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text('Last updated: June 22, 2026', style: TextStyle(color: Colors.grey.shade600, fontSize: 14)),
          const SizedBox(height: 24),
          _section('Information We Collect', 'We collect information you provide directly, such as your name, email address, and profile photo when you create an account. We also collect usage data including project metadata and app interaction patterns to improve our services.'),
          _section('How We Use Your Information', 'We use your information to provide, maintain, and improve our services, including video editing features, project storage, and user experience personalization.'),
          _section('Data Storage & Security', 'Your data is stored securely using Firebase infrastructure with industry-standard encryption. Projects and media files are stored in Firebase Storage with access controls.'),
          _section('Third-Party Services', 'We use Firebase (Google) for authentication, database, and storage services. Google Sign-In is available as an authentication option.'),
          _section('Your Rights', 'You have the right to access, update, or delete your personal information at any time through the app settings.'),
          _section('Data Retention', 'We retain your data for as long as your account is active. When you delete your account, we will delete your data within 30 days.'),
          _section('Contact Us', 'If you have any questions about this Privacy Policy, contact us at piyushpk811@gmail.com.'),
          const SizedBox(height: 32),
        ]),
      ),
    );
  }

  Widget _section(String title, String content) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Text(content, style: TextStyle(fontSize: 15, height: 1.6, color: Colors.grey.shade700)),
    ]),
  );
}
