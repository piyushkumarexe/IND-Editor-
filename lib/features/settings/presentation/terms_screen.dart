import 'package:flutter/material.dart';

class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Terms & Conditions'), leading: IconButton(icon: const Icon(Icons.arrow_back_ios_new), onPressed: () => Navigator.pop(context))),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Terms & Conditions', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text('Last updated: June 22, 2026', style: TextStyle(color: Colors.grey.shade600, fontSize: 14)),
          const SizedBox(height: 24),
          _section('Acceptance of Terms', 'By accessing and using IND Editor, you accept and agree to be bound by these Terms and Conditions.'),
          _section('User Accounts', 'You are responsible for maintaining the confidentiality of your account credentials. You must be at least 13 years old to use this service.'),
          _section('Content Ownership', 'You retain all rights to the content you create using IND Editor. By uploading media, you grant us a limited license to store and process your content.'),
          _section('Acceptable Use', 'You agree not to use IND Editor for any unlawful purpose. You will not upload content that infringes on intellectual property rights.'),
          _section('Service Availability', 'We strive to maintain continuous service but do not guarantee uninterrupted access.'),
          _section('Limitation of Liability', 'IND Editor shall not be liable for any indirect, incidental, or consequential damages resulting from your use of the service.'),
          _section('Changes to Terms', 'We reserve the right to modify these terms at any time. Continued use constitutes acceptance of modified terms.'),
          _section('Contact', 'For questions about these Terms, contact us at piyushpk811@gmail.com.'),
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
