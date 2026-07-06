import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/snackbar_helper.dart';
import '../../../core/widgets/state_views.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/project_provider.dart';

class ProjectsScreen extends ConsumerWidget {
  const ProjectsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projectsAsync = ref.watch(userProjectsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Projects'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: projectsAsync.when(
        data: (projects) {
          if (projects.isEmpty) {
            return EmptyStateView(
              icon: Icons.folder_open_rounded,
              title: 'No Projects Yet',
              message: 'Create your first project to get started.',
              action: ElevatedButton.icon(
                onPressed: () async {
                  final created = await Navigator.pushNamed(context, AppRoutes.newProject);
                  if (created == true) ref.invalidate(userProjectsProvider);
                },
                icon: const Icon(Icons.add),
                label: const Text('Create Project'),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(userProjectsProvider),
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: projects.length,
              itemBuilder: (context, index) {
                final project = projects[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(12),
                    leading: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            AppTheme.primaryColor.withValues(alpha: 0.7),
                            const Color(0xFF8B5CF6).withValues(alpha: 0.7),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.video_camera_back_rounded, color: Colors.white),
                    ),
                    title: Text(project.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      'Created ${project.createdAt.day}/${project.createdAt.month}/${project.createdAt.year}',
                      style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
                    ),
                    onTap: () => Navigator.pushNamed(
                      context,
                      AppRoutes.editor,
                      arguments: {'projectId': project.projectId},
                    ),
                    trailing: PopupMenuButton<String>(
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'open', child: Text('Open')),
                        PopupMenuItem(value: 'delete', child: Text('Delete', style: TextStyle(color: Colors.red))),
                      ],
                      onSelected: (value) async {
                        if (value == 'open') {
                          await Navigator.pushNamed(
                            context,
                            AppRoutes.editor,
                            arguments: {'projectId': project.projectId},
                          );
                          ref.invalidate(userProjectsProvider);
                        }
                        if (value == 'delete') {
                          await _deleteProject(context, ref, project.projectId);
                        }
                      },
                    ),
                  ),
                );
              },
            ),
          );
        },
        loading: () => const LoadingStateView(message: 'Loading projects...'),
        error: (e, _) => ErrorStateView(
          title: 'Failed to load projects',
          message: e.toString(),
          onRetry: () => ref.invalidate(userProjectsProvider),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          final created = await Navigator.pushNamed(context, AppRoutes.newProject);
          if (created == true) ref.invalidate(userProjectsProvider);
        },
        backgroundColor: AppTheme.primaryColor,
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }

  Future<void> _deleteProject(BuildContext context, WidgetRef ref, String projectId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Project'),
        content: const Text('Are you sure? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await ref.read(firestoreServiceProvider).deleteProject(projectId);
      ref.invalidate(userProjectsProvider);
      if (context.mounted) SnackbarHelper.showSuccess(context, 'Project deleted');
    } catch (e) {
      if (context.mounted) SnackbarHelper.showError(context, 'Failed to delete');
    }
  }
}
