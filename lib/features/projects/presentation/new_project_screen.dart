import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/config/routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/snackbar_helper.dart';
import '../../../core/utils/validators.dart';
import '../../../models/project_model.dart';
import '../../../providers/auth_provider.dart';

class NewProjectScreen extends ConsumerStatefulWidget {
  const NewProjectScreen({super.key});

  @override
  ConsumerState<NewProjectScreen> createState() => _NewProjectScreenState();
}

class _NewProjectScreenState extends ConsumerState<NewProjectScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController(text: 'New Project');
  final ImagePicker _picker = ImagePicker();
  bool _isLoading = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _createProject({
    String? initialImportPath,
    String? initialImportType,
    String? initialImportName,
  }) async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      final user = ref.read(currentUserProvider);
      if (user == null) {
        if (mounted) SnackbarHelper.showError(context, 'Please log in first');
        return;
      }
      final now = DateTime.now();
      final projectId = await ref.read(firestoreServiceProvider).createProject(
            ProjectModel(
              projectId: '',
              userId: user.uid,
              title: _nameController.text.trim(),
              thumbnail: '',
              createdAt: now,
              updatedAt: now,
              exportSettings: const {'resolution': '1080p', 'format': 'mp4'},
            ),
          );
      if (!mounted) return;
      SnackbarHelper.showSuccess(context, 'Project created!');
      Navigator.pushReplacementNamed(
        context,
        AppRoutes.editor,
        arguments: {
          'projectId': projectId,
          if (initialImportPath != null) 'initialImportPath': initialImportPath,
          if (initialImportType != null) 'initialImportType': initialImportType,
          if (initialImportName != null) 'initialImportName': initialImportName,
        },
      );
    } catch (_) {
      if (mounted) {
        SnackbarHelper.showError(context, 'Failed to create project. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _pickMediaAndCreate({required bool video}) async {
    try {
      final XFile? picked = video
          ? await _picker.pickVideo(
              source: ImageSource.gallery,
              maxDuration: const Duration(minutes: 30),
            )
          : await _picker.pickImage(
              source: ImageSource.gallery,
              maxWidth: 3840,
              maxHeight: 2160,
            );
      if (picked == null) return;
      await _createProject(
        initialImportPath: picked.path,
        initialImportType: video ? 'video' : 'image',
        initialImportName: picked.name,
      );
    } catch (_) {
      if (mounted) {
        SnackbarHelper.showError(context, video ? 'Failed to choose video' : 'Failed to choose photo');
      }
    }
  }

  Widget _mediaSourceCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required List<Color> colors,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        height: 152,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors),
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: colors.first.withValues(alpha: 0.20),
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: Colors.white, size: 20),
            ),
            const Spacer(),
            Text(
              title,
              style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.3),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0B12),
      appBar: AppBar(
        title: const Text('Create Project'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: const Color(0xFF14141D),
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: Colors.white10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 58,
                      height: 58,
                      decoration: BoxDecoration(
                        gradient: AppTheme.primaryGradient,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 28),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Start a new edit',
                      style: TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Choose media from your gallery or start with a blank black canvas.',
                      style: TextStyle(color: Colors.white54, fontSize: 13, height: 1.45),
                    ),
                    const SizedBox(height: 24),
                    TextFormField(
                      controller: _nameController,
                      textInputAction: TextInputAction.done,
                      validator: Validators.validateProjectName,
                      autofocus: true,
                      onFieldSubmitted: (_) => _createProject(),
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        labelText: 'Project Name',
                        hintText: 'Enter project name',
                        prefixIcon: const Icon(Icons.edit_outlined),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.04),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: _mediaSourceCard(
                      icon: Icons.video_library_rounded,
                      title: 'Choose Video',
                      subtitle: 'Import a clip from gallery',
                      colors: const [Color(0xFF8B7CFF), Color(0xFF655BFF)],
                      onTap: _isLoading ? null : () => _pickMediaAndCreate(video: true),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _mediaSourceCard(
                      icon: Icons.photo_library_rounded,
                      title: 'Choose Photo',
                      subtitle: 'Import an image from gallery',
                      colors: const [Color(0xFF00C2FF), Color(0xFF0EA5E9)],
                      onTap: _isLoading ? null : () => _pickMediaAndCreate(video: false),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _isLoading ? null : () => _createProject(),
                icon: _isLoading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.crop_square_rounded),
                label: const Text('Blank Black Canvas'),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: _isLoading ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
