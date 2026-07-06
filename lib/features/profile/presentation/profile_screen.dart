import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/snackbar_helper.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/state_views.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/storage_service.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});
  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _nameController = TextEditingController();
  final _storageService = StorageService();
  bool _isEditingName = false;
  bool _isUpdatingPhoto = false;
  bool _isUpdatingName = false;

  @override
  void dispose() { _nameController.dispose(); super.dispose(); }

  Future<void> _pickAndUploadPhoto() async {
    final pickedFile = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 512, maxHeight: 512, imageQuality: 80);
    if (pickedFile == null) return;
    setState(() => _isUpdatingPhoto = true);
    try {
      final user = ref.read(currentUserProvider);
      if (user == null) return;
      final downloadUrl = await _storageService.uploadProfilePhoto(user.uid, File(pickedFile.path));
      await ref.read(authServiceProvider).updateProfilePhoto(downloadUrl);
      await ref.read(firestoreServiceProvider).updateUser(user.uid, {'profilePhoto': downloadUrl});
      ref.invalidate(userModelProvider);
      if (mounted) SnackbarHelper.showSuccess(context, 'Profile photo updated!');
    } catch (e) {
      if (mounted) SnackbarHelper.showError(context, 'Failed to update photo');
    } finally {
      if (mounted) setState(() => _isUpdatingPhoto = false);
    }
  }

  Future<void> _updateName() async {
    final error = Validators.validateName(_nameController.text);
    if (error != null) { SnackbarHelper.showError(context, error); return; }
    setState(() => _isUpdatingName = true);
    try {
      final user = ref.read(currentUserProvider);
      if (user == null) return;
      await ref.read(authServiceProvider).updateDisplayName(_nameController.text.trim());
      await ref.read(firestoreServiceProvider).updateUser(user.uid, {'name': _nameController.text.trim()});
      ref.invalidate(userModelProvider);
      setState(() => _isEditingName = false);
      if (mounted) SnackbarHelper.showSuccess(context, 'Name updated!');
    } catch (e) {
      if (mounted) SnackbarHelper.showError(context, 'Failed to update name');
    } finally {
      if (mounted) setState(() => _isUpdatingName = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(userModelProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Profile'), leading: IconButton(icon: const Icon(Icons.arrow_back_ios_new), onPressed: () => Navigator.pop(context))),
      body: userAsync.when(
        data: (userData) {
          if (userData == null) {
            return ErrorStateView(
              title: 'User data not found',
              message: 'Your profile document is missing. Sign out and sign in again to recreate it.',
              onRetry: () => ref.invalidate(userModelProvider),
            );
          }
          if (!_isEditingName) _nameController.text = userData.name;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              const SizedBox(height: 20),
              Center(child: Stack(children: [
                CircleAvatar(radius: 60, backgroundColor: AppTheme.primaryColor.withValues(alpha: 0.1),
                  backgroundImage: userData.profilePhoto.isNotEmpty ? NetworkImage(userData.profilePhoto) : null,
                  child: _isUpdatingPhoto ? const CircularProgressIndicator() : userData.profilePhoto.isEmpty ? Text(userData.name.isNotEmpty ? userData.name[0].toUpperCase() : 'U', style: const TextStyle(color: AppTheme.primaryColor, fontWeight: FontWeight.bold, fontSize: 40)) : null),
                Positioned(bottom: 0, right: 0, child: GestureDetector(onTap: _pickAndUploadPhoto,
                  child: Container(width: 40, height: 40, decoration: BoxDecoration(color: AppTheme.primaryColor, shape: BoxShape.circle, border: Border.all(color: Theme.of(context).scaffoldBackgroundColor, width: 3)),
                    child: const Icon(Icons.camera_alt, color: Colors.white, size: 20)))),
              ])),
              const SizedBox(height: 32),
              Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  const Text('Display Name', style: TextStyle(fontSize: 14, color: Colors.grey)),
                  if (!_isEditingName) IconButton(icon: const Icon(Icons.edit, size: 20), onPressed: () => setState(() => _isEditingName = true)),
                ]),
                if (_isEditingName) ...[
                  const SizedBox(height: 8),
                  TextFormField(controller: _nameController, autofocus: true, decoration: const InputDecoration(hintText: 'Enter your name', prefixIcon: Icon(Icons.person_outlined))),
                  const SizedBox(height: 12),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(onPressed: () { setState(() => _isEditingName = false); _nameController.text = userData.name; }, child: const Text('Cancel')),
                    const SizedBox(width: 8),
                    ElevatedButton(onPressed: _isUpdatingName ? null : _updateName, child: _isUpdatingName ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Save')),
                  ]),
                ] else ...[
                  const SizedBox(height: 4),
                  Text(userData.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                ],
              ]))),
              const SizedBox(height: 12),
              Card(child: ListTile(leading: Container(width: 40, height: 40, decoration: BoxDecoration(color: const Color(0xFF10B981).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.email_outlined, color: Color(0xFF10B981))),
                title: const Text('Email', style: TextStyle(fontSize: 14, color: Colors.grey)), subtitle: Text(userData.email, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)))),
              const SizedBox(height: 12),
              Card(child: ListTile(leading: Container(width: 40, height: 40, decoration: BoxDecoration(color: const Color(0xFFF59E0B).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.calendar_today_outlined, color: Color(0xFFF59E0B))),
                title: const Text('Member Since', style: TextStyle(fontSize: 14, color: Colors.grey)), subtitle: Text(DateFormat('MMMM d, yyyy').format(userData.createdAt), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)))),
              const SizedBox(height: 12),
              Card(child: ListTile(leading: Container(width: 40, height: 40, decoration: BoxDecoration(color: const Color(0xFF6366F1).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.access_time_outlined, color: Color(0xFF6366F1))),
                title: const Text('Last Login', style: TextStyle(fontSize: 14, color: Colors.grey)), subtitle: Text(DateFormat('MMMM d, yyyy • h:mm a').format(userData.lastLogin), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)))),
            ]),
          );
        },
        loading: () => const LoadingStateView(message: 'Loading profile...'),
        error: (e, _) => ErrorStateView(
          title: 'Failed to load profile',
          message: e.toString(),
          onRetry: () => ref.invalidate(userModelProvider),
        ),
      ),
    );
  }
}
