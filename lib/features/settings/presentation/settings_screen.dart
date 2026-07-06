import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/routes.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/snackbar_helper.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/state_views.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/theme_provider.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(userModelProvider);
    final isDark = ref.watch(themeModeProvider.notifier).isDarkMode;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings'), leading: IconButton(icon: const Icon(Icons.arrow_back_ios_new), onPressed: () => Navigator.pop(context))),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          userAsync.when(
            data: (userData) => Card(child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [
              CircleAvatar(radius: 30, backgroundColor: AppTheme.primaryColor.withValues(alpha: 0.1),
                backgroundImage: userData != null && userData.profilePhoto.isNotEmpty ? NetworkImage(userData.profilePhoto) : null,
                child: userData == null || userData.profilePhoto.isEmpty ? Text(userData?.name.isNotEmpty == true ? userData!.name[0].toUpperCase() : 'U', style: const TextStyle(color: AppTheme.primaryColor, fontWeight: FontWeight.bold, fontSize: 24)) : null),
              const SizedBox(width: 16),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(userData?.name ?? 'User', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(userData?.email ?? '', style: TextStyle(fontSize: 14, color: Colors.grey.shade600)),
              ])),
              IconButton(icon: const Icon(Icons.edit), onPressed: () => Navigator.pushNamed(context, AppRoutes.profile)),
            ]))),
            loading: () => const Card(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: LoadingStateView(message: 'Loading account...'),
              ),
            ),
            error: (e, _) => Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: ErrorStateView(
                  title: 'Account unavailable',
                  message: e.toString(),
                  onRetry: () => ref.invalidate(userModelProvider),
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('Account'),
          Card(child: Column(children: [
            _buildTile(icon: Icons.person_outline, color: AppTheme.primaryColor, title: 'Edit Profile', subtitle: 'Update your name and photo', onTap: () => Navigator.pushNamed(context, AppRoutes.profile)),
            _divider(),
            _buildTile(icon: Icons.lock_outline, color: const Color(0xFF10B981), title: 'Change Display Name', subtitle: 'Update your display name', onTap: () => _showChangeNameDialog(context, ref)),
          ])),
          const SizedBox(height: 24),
          _buildSectionTitle('Appearance'),
          Card(child: SwitchListTile(
            secondary: Container(width: 40, height: 40, decoration: BoxDecoration(color: const Color(0xFF6366F1).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)), child: Icon(isDark ? Icons.dark_mode : Icons.light_mode, color: const Color(0xFF6366F1))),
            title: const Text('Dark Mode'), subtitle: Text(isDark ? 'Dark theme enabled' : 'Light theme enabled'), value: isDark,
            onChanged: (v) => ref.read(themeModeProvider.notifier).setThemeMode(v ? ThemeMode.dark : ThemeMode.light),
          )),
          const SizedBox(height: 24),
          _buildSectionTitle('About'),
          Card(child: Column(children: [
            _buildTile(icon: Icons.info_outline, color: const Color(0xFFF59E0B), title: 'About IND Editor', subtitle: 'Version ${AppConstants.appVersion}', onTap: () => _showAboutDialog(context)),
            _divider(),
            _buildTile(icon: Icons.privacy_tip_outlined, color: const Color(0xFF10B981), title: 'Privacy Policy', subtitle: 'Read our privacy policy', onTap: () => Navigator.pushNamed(context, AppRoutes.privacyPolicy)),
            _divider(),
            _buildTile(icon: Icons.description_outlined, color: const Color(0xFF6366F1), title: 'Terms & Conditions', subtitle: 'Read our terms of service', onTap: () => Navigator.pushNamed(context, AppRoutes.terms)),
            _divider(),
            _buildTile(icon: Icons.support_agent, color: AppTheme.primaryColor, title: 'Contact Support', subtitle: AppConstants.supportEmail, onTap: () => _showSupportDialog(context)),
          ])),
          const SizedBox(height: 24),
          _buildSectionTitle('Account'),
          Card(child: _buildTile(icon: Icons.logout, color: Colors.red, title: 'Logout', subtitle: 'Sign out of your account', titleColor: Colors.red, onTap: () => _showLogoutDialog(context, ref))),
          const SizedBox(height: 32),
        ]),
      ),
    );
  }

  Widget _buildSectionTitle(String title) => Padding(padding: const EdgeInsets.only(left: 4, bottom: 8), child: Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.grey.shade500, letterSpacing: 0.5)));
  Widget _divider() => Divider(height: 1, indent: 72, color: Colors.grey.withValues(alpha: 0.15));

  Widget _buildTile({required IconData icon, required Color color, required String title, required String subtitle, Color? titleColor, required VoidCallback onTap}) {
    return ListTile(
      leading: Container(width: 40, height: 40, decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)), child: Icon(icon, color: color)),
      title: Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: titleColor)),
      subtitle: Text(subtitle, style: TextStyle(fontSize: 13, color: Colors.grey.shade500)),
      trailing: const Icon(Icons.chevron_right, color: Colors.grey),
      onTap: onTap,
    );
  }

  void _showChangeNameDialog(BuildContext context, WidgetRef ref) {
    final nameController = TextEditingController();
    ref.read(userModelProvider).whenData((user) { if (user != null) nameController.text = user.name; });
    showDialog(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Change Display Name'),
      content: TextFormField(controller: nameController, autofocus: true, decoration: const InputDecoration(labelText: 'Display Name', hintText: 'Enter new name')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ElevatedButton(onPressed: () async {
          final error = Validators.validateName(nameController.text);
          if (error != null) { SnackbarHelper.showError(ctx, error); return; }
          try {
            final user = ref.read(currentUserProvider);
            if (user == null) return;
            await ref.read(authServiceProvider).updateDisplayName(nameController.text.trim());
            await ref.read(firestoreServiceProvider).updateUser(user.uid, {'name': nameController.text.trim()});
            ref.invalidate(userModelProvider);
            if (ctx.mounted) Navigator.pop(ctx);
            if (context.mounted) SnackbarHelper.showSuccess(context, 'Name updated!');
          } catch (e) { if (ctx.mounted) SnackbarHelper.showError(ctx, 'Failed to update name'); }
        }, child: const Text('Save')),
      ],
    ));
  }

  void _showAboutDialog(BuildContext context) {
    showDialog(context: context, builder: (ctx) => AlertDialog(
      title: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.asset(AppConstants.logoAsset, width: 40, height: 40, fit: BoxFit.cover),
        ),
        const SizedBox(width: 12),
        const Text('About IND Editor'),
      ]),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Version ${AppConstants.appVersion}'),
        const SizedBox(height: 8),
        Text(AppConstants.appDescription, style: TextStyle(color: Colors.grey.shade600)),
        const SizedBox(height: 16),
        const Text('A professional mobile video editing application.', style: TextStyle(height: 1.5)),
        const SizedBox(height: 12),
        Text('Support: ${AppConstants.supportEmail}', style: const TextStyle(height: 1.5)),
      ]),
      actions: [ElevatedButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
    ));
  }

  void _showSupportDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Contact Support'),
        content: SelectableText(
          'For help, feedback, or bug reports contact:\n\n${AppConstants.supportEmail}',
        ),
        actions: [
          ElevatedButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }

  void _showLogoutDialog(BuildContext context, WidgetRef ref) {
    showDialog(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Logout'),
      content: const Text('Are you sure you want to logout?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ElevatedButton(onPressed: () async {
          Navigator.pop(ctx);
          try {
            await ref.read(authServiceProvider).signOut();
            if (context.mounted) Navigator.pushNamedAndRemoveUntil(context, AppRoutes.login, (route) => false);
          } catch (e) { if (context.mounted) SnackbarHelper.showError(context, 'Failed to logout'); }
        }, style: ElevatedButton.styleFrom(backgroundColor: Colors.red), child: const Text('Logout')),
      ],
    ));
  }
}
