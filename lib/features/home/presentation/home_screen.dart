import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/config/routes.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/snackbar_helper.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/state_views.dart';
import '../../../models/project_model.dart';
import '../../../models/user_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/project_provider.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with SingleTickerProviderStateMixin {
  int _currentIndex = 0;
  late AnimationController _fabController;
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _fabController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _fabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(userModelProvider);
    final projectsAsync = ref.watch(userProjectsProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FC),
      body: SafeArea(
        child: IndexedStack(
          index: _currentIndex,
          children: [
            _buildHomeContent(context, userAsync, projectsAsync),
            _buildProjectsTab(context, projectsAsync, ref),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF111827),
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 18, offset: const Offset(0, 8)),
          ],
        ),
        child: BottomNavigationBar(
          currentIndex: _currentIndex,
          elevation: 0,
          backgroundColor: Colors.transparent,
          onTap: (index) {
            if (index == 2) {
              Navigator.pushNamed(context, AppRoutes.settings).then((_) => ref.invalidate(userModelProvider));
            } else {
              setState(() => _currentIndex = index);
            }
          },
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.auto_awesome_mosaic_rounded), label: 'Edit'),
            BottomNavigationBarItem(icon: Icon(Icons.folder_rounded), label: 'Projects'),
            BottomNavigationBarItem(icon: Icon(Icons.person_rounded), label: 'Me'),
          ],
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _currentIndex == 1
          ? FloatingActionButton.extended(
              onPressed: _showCreateProjectFlow,
              backgroundColor: const Color(0xFF111827),
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('New Project', style: TextStyle(fontWeight: FontWeight.w800)),
            )
          : null,
    );
  }

  Widget _buildHomeContent(
    BuildContext context,
    AsyncValue<UserModel?> userAsync,
    AsyncValue<List<ProjectModel>> projectsAsync,
  ) {
    return RefreshIndicator(
      color: AppTheme.primaryColor,
      backgroundColor: Colors.white,
      onRefresh: () async {
        ref.invalidate(userModelProvider);
        ref.invalidate(userProjectsProvider);
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 120),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF2F63FF), Color(0xFF23B9F6), Color(0xFFB2F2FF)],
                ),
              ),
              child: Column(
                children: [
                  _buildAppBar(context, userAsync),
                  _buildHeroSection(context),
                ],
              ),
            ),
            Container(
              width: double.infinity,
              color: const Color(0xFFF6F8FC),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildTemplatesSection(context),
                  _buildToolsSection(context),
                  _buildEffectsSection(context),
                  _buildRecentProjectsSection(context, projectsAsync),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAppBar(
    BuildContext context,
    AsyncValue<UserModel?> userAsync,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
      child: Row(
        children: [
          const Text('Import', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFF0F172A))),
          const Spacer(),
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.24),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.search_rounded, color: Colors.black87),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: () => Navigator.pushNamed(context, AppRoutes.profile),
            child: userAsync.when(
              data: (userData) => CircleAvatar(
                radius: 22,
                backgroundColor: Colors.white,
                backgroundImage: userData != null && userData.profilePhoto.isNotEmpty ? NetworkImage(userData.profilePhoto) : null,
                child: userData == null || userData.profilePhoto.isEmpty
                    ? Text(
                        userData?.name.isNotEmpty == true ? userData!.name[0].toUpperCase() : 'U',
                        style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold),
                      )
                    : null,
              ),
              loading: () => const CircleAvatar(radius: 22, backgroundColor: Colors.white, child: CircularProgressIndicator(strokeWidth: 2)),
              error: (_, __) => const CircleAvatar(radius: 22, backgroundColor: Colors.white, child: Icon(Icons.person)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroSection(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Video create', style: TextStyle(fontSize: 14, color: Color(0xFF0F172A), fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Get started',
                  style: TextStyle(fontSize: 42, fontWeight: FontWeight.w900, color: Color(0xFF0F172A), height: 1.0),
                ),
              ),
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.32), borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.chevron_right_rounded, color: Colors.black87),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: _quickCreateCard(
                  icon: Icons.add_box_rounded,
                  title: 'New video',
                  onTap: () => _createProjectFromPicker(video: true),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _quickCreateCard(
                  icon: Icons.photo_library_rounded,
                  title: 'Edit photo',
                  onTap: () => _createProjectFromPicker(video: false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 82,
            child: Row(
              children: [
                _recentMediaThumb(),
                const SizedBox(width: 10),
                ...List.generate(
                  4,
                  (index) => Expanded(
                    child: Container(
                      margin: EdgeInsets.only(right: index == 3 ? 0 : 10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.24),
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Text('Made by Piyush', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
        ],
      ),
    );
  }

  Widget _quickCreateCard({required IconData icon, required String title, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        height: 126,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 14, offset: const Offset(0, 6))],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 34, color: const Color(0xFF111827)),
            const SizedBox(height: 12),
            Text(title, style: const TextStyle(color: Color(0xFF111827), fontSize: 17, fontWeight: FontWeight.w900)),
          ],
        ),
      ),
    );
  }

  Widget _recentMediaThumb() {
    return Container(
      width: 72,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        image: const DecorationImage(image: AssetImage(AppConstants.logoAsset), fit: BoxFit.cover),
      ),
      child: Align(
        alignment: Alignment.bottomLeft,
        child: Container(
          margin: const EdgeInsets.all(6),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(10)),
          child: const Text('Recent', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }

  Widget _buildTemplatesSection(BuildContext context) {
    final templates = _templates;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Trending Templates',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Color(0xFF111827)),
              ),
              TextButton(
                onPressed: () => Navigator.pushNamed(context, AppRoutes.projects),
                child: const Text('See All'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 210,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: templates.length,
            itemBuilder: (context, index) {
              final template = templates[index];
                return AnimatedOpacity(
                opacity: 1.0,
                duration: Duration(milliseconds: 400 + index * 100),
                child: _TemplateCard(
                  template: template,
                  onTap: () => _useTemplate(template),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildToolsSection(BuildContext context) {
    final tools = _tools;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Creative Tools',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Color(0xFF111827)),
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(26),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 16, offset: const Offset(0, 8))],
            ),
            child: GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 14,
                mainAxisSpacing: 18,
                childAspectRatio: 0.95,
              ),
              itemCount: tools.length,
              itemBuilder: (context, index) {
                final tool = tools[index];
                return _ToolItem(
                  icon: tool.icon,
                  label: tool.label,
                  color: tool.color,
                  onTap: () => _handleToolTap(tool.label),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEffectsSection(BuildContext context) {
    final effects = _effects;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Popular Effects',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Color(0xFF111827)),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 96,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: effects.length,
              itemBuilder: (context, index) {
                final effect = effects[index];
                return _EffectChip(
                  label: effect.label,
                  icon: effect.icon,
                  gradient: effect.gradient,
                  onTap: () => _handleToolTap(effect.label),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentProjectsSection(
    BuildContext context,
    AsyncValue<List<ProjectModel>> projectsAsync,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Recent Projects',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Color(0xFF111827)),
              ),
              TextButton(
                onPressed: () => setState(() => _currentIndex = 1),
                child: const Text('See All'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          projectsAsync.when(
            data: (projects) {
              if (projects.isEmpty) return _buildEmptyProjectsCard();
              return Column(
                children: projects
                    .take(3)
                    .map((p) => _buildProjectCard(context, p, ref))
                    .toList(),
              );
            },
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(),
              ),
            ),
            error: (_, __) => Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  children: [
                    Icon(Icons.error_outline, size: 48, color: Colors.grey.shade400),
                    const SizedBox(height: 8),
                    Text(
                      'Failed to load projects',
                      style: TextStyle(color: Colors.grey.shade600),
                    ),
                    TextButton(
                      onPressed: () => ref.invalidate(userProjectsProvider),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProjectsTab(
    BuildContext context,
    AsyncValue<List<ProjectModel>> projectsAsync,
    WidgetRef ref,
  ) {
    return projectsAsync.when(
      data: (projects) {
        if (projects.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.folder_open_rounded, size: 80, color: Colors.grey.shade300),
                const SizedBox(height: 16),
                Text(
                  'No Projects Yet',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Create your first project to get started',
                  style: TextStyle(color: Colors.grey.shade500),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: _showCreateProjectFlow,
                  icon: const Icon(Icons.add),
                  label: const Text('Create Project'),
                ),
              ],
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(20),
          itemCount: projects.length,
          itemBuilder: (context, index) => _buildProjectCard(
            context,
            projects[index],
            ref,
          ),
        );
      },
      loading: () => const LoadingStateView(message: 'Loading projects...'),
      error: (e, _) => ErrorStateView(
        title: 'Failed to load projects',
        message: e.toString(),
        onRetry: () => ref.invalidate(userProjectsProvider),
      ),
    );
  }

  Widget _buildEmptyProjectsCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        children: [
          Icon(Icons.video_camera_back_outlined, size: 48, color: Colors.grey.shade400),
          const SizedBox(height: 12),
          Text(
            'No projects yet',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Tap "New Project" to get started',
            style: TextStyle(fontSize: 14, color: Colors.grey.shade500),
          ),
        ],
      ),
    );
  }

  Widget _buildProjectCard(BuildContext context, ProjectModel project, WidgetRef ref) {
    return GestureDetector(
      onTap: () => Navigator.pushNamed(
        context,
        AppRoutes.editor,
        arguments: {'projectId': project.projectId},
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: AppTheme.primaryColor.withValues(alpha: 0.06),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                gradient: AppTheme.primaryGradient,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(Icons.video_camera_back_rounded, color: Colors.white),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    project.title,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Updated ${_formatDate(project.updatedAt)}',
                    style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
                  ),
                ],
              ),
            ),
            PopupMenuButton(
              icon: Icon(Icons.more_vert, color: Colors.grey.shade500),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'open', child: Text('Open')),
                PopupMenuItem(value: 'rename', child: Text('Rename')),
                PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
                PopupMenuItem(value: 'delete', child: Text('Delete', style: TextStyle(color: Colors.red))),
              ],
              onSelected: (value) {
                switch (value) {
                  case 'open':
                    Navigator.pushNamed(
                      context,
                      AppRoutes.editor,
                      arguments: {'projectId': project.projectId},
                    );
                    break;
                  case 'rename':
                    _renameProject(context, ref, project);
                    break;
                  case 'duplicate':
                    _duplicateProject(context, ref, project);
                    break;
                  case 'delete':
                    _deleteProject(context, ref, project.projectId);
                    break;
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCreateProjectFlow() async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Color(0xFF17171F),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(width: 44, height: 4, margin: const EdgeInsets.only(bottom: 18), decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(999)))),
            const Text('Create Project', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            const Text('Start from gallery media or open a blank black canvas.', style: TextStyle(color: Colors.white54, fontSize: 13)),
            const SizedBox(height: 18),
            Row(children: [
              Expanded(child: _createFlowTile(ctx, Icons.video_library_rounded, 'Choose Video', 'Import a video clip from gallery', const [Color(0xFF8B7CFF), Color(0xFF655BFF)], () async {
                Navigator.pop(ctx);
                await _createProjectFromPicker(video: true);
              })),
              const SizedBox(width: 12),
              Expanded(child: _createFlowTile(ctx, Icons.photo_library_rounded, 'Choose Photo', 'Import an image from gallery', const [Color(0xFF00C2FF), Color(0xFF0EA5E9)], () async {
                Navigator.pop(ctx);
                await _createProjectFromPicker(video: false);
              })),
            ]),
            const SizedBox(height: 12),
            _createFlowWideTile(ctx, Icons.crop_square_rounded, 'Blank Black Canvas', 'Create a new empty project without media', () async {
              Navigator.pop(ctx);
              await Navigator.pushNamed(context, AppRoutes.newProject);
            }),
          ]),
        ),
      ),
    );
  }

  Widget _createFlowTile(BuildContext ctx, IconData icon, String title, String subtitle, List<Color> colors, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        height: 156,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors),
          borderRadius: BorderRadius.circular(22),
          boxShadow: [BoxShadow(color: colors.first.withValues(alpha: 0.22), blurRadius: 16, offset: const Offset(0, 8))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 38, height: 38, decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(14)), child: Icon(icon, color: Colors.white, size: 20)),
          const Spacer(),
          Text(title, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Text(subtitle, style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.3)),
        ]),
      ),
    );
  }

  Widget _createFlowWideTile(BuildContext ctx, IconData icon, String title, String subtitle, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF1F1F2B),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white10),
        ),
        child: Row(children: [
          Container(width: 42, height: 42, decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(14)), child: Icon(icon, color: Colors.white, size: 22)),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(subtitle, style: const TextStyle(color: Colors.white54, fontSize: 12)),
          ])),
          const Icon(Icons.chevron_right_rounded, color: Colors.white54),
        ]),
      ),
    );
  }

  Future<void> _createProjectFromPicker({required bool video}) async {
    try {
      final XFile? picked = video
          ? await _picker.pickVideo(source: ImageSource.gallery, maxDuration: const Duration(minutes: 30))
          : await _picker.pickImage(source: ImageSource.gallery, maxWidth: 3840, maxHeight: 2160);
      if (picked == null || !mounted) return;
      await _createAndOpenProject(
        title: video ? 'Video Project' : 'Photo Project',
        initialImportPath: picked.path,
        initialImportType: video ? 'video' : 'image',
        initialImportName: picked.name,
      );
    } catch (_) {
      if (mounted) SnackbarHelper.showError(context, video ? 'Failed to choose video' : 'Failed to choose photo');
    }
  }

  Future<void> _createAndOpenProject({
    String? title,
    String? initialTool,
    String? canvasRatio,
    String? initialImportPath,
    String? initialImportType,
    String? initialImportName,
    Map<String, dynamic>? extraSettings,
  }) async {
    try {
      final user = ref.read(currentUserProvider);
      if (user == null) {
        if (!mounted) return;
        SnackbarHelper.showError(context, 'Please log in first');
        return;
      }
      final now = DateTime.now();
      final baseSettings = <String, dynamic>{'resolution': '1080p', 'format': 'mp4'};
      if (extraSettings != null) baseSettings.addAll(extraSettings);

      final projectId = await ref.read(firestoreServiceProvider).createProject(ProjectModel(
        projectId: '',
        userId: user.uid,
        title: title?.trim().isNotEmpty == true ? title!.trim() : 'Untitled Project',
        thumbnail: '',
        createdAt: now,
        updatedAt: now,
        exportSettings: baseSettings,
      ));
      ref.invalidate(userProjectsProvider);
      if (!mounted) return;
      await Navigator.pushNamed(
        context,
        AppRoutes.editor,
        arguments: {
          'projectId': projectId,
          if (initialTool != null) 'initialTool': initialTool,
          if (canvasRatio != null) 'canvasRatio': canvasRatio,
          if (initialImportPath != null) 'initialImportPath': initialImportPath,
          if (initialImportType != null) 'initialImportType': initialImportType,
          if (initialImportName != null) 'initialImportName': initialImportName,
        },
      );
    } catch (e) {
      if (!mounted) return;
      SnackbarHelper.showError(context, 'Failed to create project');
    }
  }

  Future<void> _openMostRecentProject({String? initialTool, String? canvasRatio}) async {
    final projects = await ref.read(userProjectsProvider.future);
    if (projects.isEmpty) {
      if (!mounted) return;
      await _createAndOpenProject(
        title: 'Quick Edit',
        initialTool: initialTool,
        canvasRatio: canvasRatio,
      );
      return;
    }
    if (!mounted) return;
    final project = projects.first;
    await Navigator.pushNamed(
      context,
      AppRoutes.editor,
      arguments: {
        'projectId': project.projectId,
        if (initialTool != null) 'initialTool': initialTool,
        if (canvasRatio != null) 'canvasRatio': canvasRatio,
      },
    );
  }

  void _handleToolTap(String label) {
    switch (label) {
      case 'New Project':
      case 'Start Editing':
        _showCreateProjectFlow();
        break;
      case 'My Projects':
        setState(() => _currentIndex = 1);
        break;
      case 'Trim':
      case 'Split':
      case 'Speed':
      case 'Rotate':
      case 'Reverse':
      case 'Freeze':
      case 'Export':
        _openMostRecentProject(initialTool: 'Edit');
        break;
      case 'Text':
        _openMostRecentProject(initialTool: 'Text');
        break;
      case 'Audio':
      case 'Voice':
        _openMostRecentProject(initialTool: 'Audio');
        break;
      case 'PIP':
        _openMostRecentProject(initialTool: 'PIP');
        break;
      case 'Filters':
        _openMostRecentProject(initialTool: 'Filters');
        break;
      case 'Effects':
        _openMostRecentProject(initialTool: 'Effects');
        break;
      case 'Remove BG':
        _openMostRecentProject(initialTool: 'Remove BG');
        break;
      case 'Canvas':
        _openMostRecentProject(initialTool: 'Canvas');
        break;
      case 'Transition':
        _openMostRecentProject(initialTool: 'Transition');
        break;
      default:
        if (!mounted) return;
        SnackbarHelper.showInfo(context, '$label is ready');
    }
  }

  Future<void> _useTemplate(_TemplateData template) async {
    final settings = <String, dynamic>{
      'resolution': '1080p',
      'format': 'mp4',
      'template': template.title,
      'templateCategory': template.category,
      'templateDuration': template.duration,
      'templateDescription': template.description,
      'defaultFilter': template.filter,
      'defaultEffect': template.effect,
      'canvasRatio': template.canvasRatio,
    };
    await _createAndOpenProject(
      title: template.title,
      canvasRatio: template.canvasRatio,
      extraSettings: settings,
    );
  }

  String _formatDate(DateTime date) {
    final diff = DateTime.now().difference(date);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${date.day}/${date.month}/${date.year}';
  }

  void _renameProject(BuildContext context, WidgetRef ref, ProjectModel project) {
    final controller = TextEditingController(text: project.title);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Project'),
        content: TextFormField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Project Name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final error = Validators.validateProjectName(controller.text);
              if (error != null) {
                SnackbarHelper.showError(ctx, error);
                return;
              }
              try {
                await ref
                    .read(firestoreServiceProvider)
                    .updateProject(project.projectId, {'title': controller.text.trim()});
                ref.invalidate(userProjectsProvider);
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) SnackbarHelper.showSuccess(context, 'Project renamed');
              } catch (e) {
                if (ctx.mounted) SnackbarHelper.showError(ctx, 'Failed to rename');
              }
            },
            child: const Text('Rename'),
          ),
        ],
      ),
    );
  }

  Future<void> _duplicateProject(BuildContext context, WidgetRef ref, ProjectModel project) async {
    try {
      await ref.read(firestoreServiceProvider).duplicateProject(project);
      ref.invalidate(userProjectsProvider);
      if (context.mounted) SnackbarHelper.showSuccess(context, 'Project duplicated');
    } catch (e) {
      if (context.mounted) SnackbarHelper.showError(context, 'Failed to duplicate');
    }
  }

  Future<void> _deleteProject(BuildContext context, WidgetRef ref, String projectId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Project'),
        content: const Text('Are you sure? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      try {
        await ref.read(firestoreServiceProvider).deleteProject(projectId);
        ref.invalidate(userProjectsProvider);
        if (context.mounted) SnackbarHelper.showSuccess(context, 'Project deleted');
      } catch (e) {
        if (context.mounted) SnackbarHelper.showError(context, 'Failed to delete');
      }
    }
  }

  List<_TemplateData> get _templates => const [
        _TemplateData(
          'Cinematic Reel',
          'Trending',
          '0:15',
          'Dramatic filters, slow zoom, beat-synced cuts',
          LinearGradient(colors: [Color(0xFF1A1A2E), Color(0xFF16213E)]),
          Icons.movie_filter_rounded,
          'vivid',
          'cinematic',
          '9:16',
        ),
        _TemplateData(
          'Vlog Intro',
          'Vlog',
          '0:08',
          'Clean title card, upbeat transition, name text',
          LinearGradient(colors: [Color(0xFF2D3436), Color(0xFF636E72)]),
          Icons.video_camera_back_rounded,
          'warm',
          'none',
          '9:16',
        ),
        _TemplateData(
          'Birthday Celebration',
          'Social',
          '0:20',
          'Colorful confetti style, happy text overlays',
          LinearGradient(colors: [Color(0xFFFF6B6B), Color(0xFFFFD93D)]),
          Icons.cake_rounded,
          'vivid',
          'glow',
          '9:16',
        ),
        _TemplateData(
          'Travel Montage',
          'Travel',
          '0:25',
          'Wide cinematic crop, location titles, vintage tone',
          LinearGradient(colors: [Color(0xFF00C9FF), Color(0xFF92FE9D)]),
          Icons.flight_takeoff_rounded,
          'vintage',
          'cinematic',
          '16:9',
        ),
        _TemplateData(
          'Product Showcase',
          'Business',
          '0:12',
          'Clean white background, feature highlights, smooth zoom',
          LinearGradient(colors: [Color(0xFF667EEA), Color(0xFF764BA2)]),
          Icons.shopping_bag_rounded,
          'chrome',
          'zoom',
          '1:1',
        ),
        _TemplateData(
          'Gaming Highlights',
          'Gaming',
          '0:30',
          'Fast cuts, glitch effects, neon glow overlays',
          LinearGradient(colors: [Color(0xFF0F0C29), Color(0xFF302B63)]),
          Icons.sports_esports_rounded,
          'noir',
          'glitch',
          '16:9',
        ),
      ];

  List<_ToolData> get _tools => const [
        _ToolData('Trim', Icons.content_cut_rounded, Color(0xFF7C5CFF)),
        _ToolData('Split', Icons.call_split_rounded, Color(0xFF00E5FF)),
        _ToolData('Speed', Icons.speed_rounded, Color(0xFFFFB347)),
        _ToolData('Text', Icons.title_rounded, Color(0xFFFF5E8A)),
        _ToolData('Audio', Icons.music_note_rounded, Color(0xFF00C9FF)),
        _ToolData('Voice', Icons.mic_rounded, Color(0xFFFF7A59)),
        _ToolData('PIP', Icons.picture_in_picture_alt_rounded, Color(0xFF7C5CFF)),
        _ToolData('Filters', Icons.filter_vintage_rounded, Color(0xFF9D85FF)),
        _ToolData('Effects', Icons.auto_awesome_rounded, Color(0xFFFF6B6B)),
        _ToolData('Remove BG', Icons.auto_fix_high_rounded, Color(0xFF00C853)),
        _ToolData('Canvas', Icons.crop_free_rounded, Color(0xFFFFAB00)),
        _ToolData('Transition', Icons.animation_rounded, Color(0xFF00B0FF)),
        _ToolData('Rotate', Icons.rotate_right_rounded, Color(0xFF651FFF)),
        _ToolData('Reverse', Icons.flip_camera_android_rounded, Color(0xFFFF3D00)),
      ];

  List<_EffectData> get _effects => const [
        _EffectData('Glitch', Icons.bolt_rounded, LinearGradient(
          colors: [Color(0xFF00E5FF), Color(0xFFFF5E8A), Color(0xFF7C5CFF)],
        )),
        _EffectData('Neon', Icons.lightbulb_rounded, LinearGradient(
          colors: [Color(0xFF9D85FF), Color(0xFF00E5FF)],
        )),
        _EffectData('Vintage', Icons.filter_b_and_w_rounded, LinearGradient(
          colors: [Color(0xFFD4A373), Color(0xFFFAEDCD)],
        )),
        _EffectData('Zoom', Icons.zoom_in_rounded, LinearGradient(
          colors: [Color(0xFFFFB347), Color(0xFFFF5E8A)],
        )),
        _EffectData('Flash', Icons.flash_on_rounded, LinearGradient(
          colors: [Color(0xFFFFFFFF), Color(0xFFFFD93D)],
        )),
        _EffectData('Shake', Icons.vibration_rounded, LinearGradient(
          colors: [Color(0xFF667EEA), Color(0xFF764BA2)],
        )),
      ];
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({required this.template, required this.onTap});

  final _TemplateData template;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 164,
        margin: const EdgeInsets.only(right: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 16, offset: const Offset(0, 8))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 110,
                decoration: BoxDecoration(gradient: template.gradient),
                child: Stack(
                  children: [
                    Positioned(
                      top: 12,
                      left: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.42), borderRadius: BorderRadius.circular(999)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.timer_rounded, color: Colors.white70, size: 10),
                          const SizedBox(width: 4),
                          Text(template.duration, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                        ]),
                      ),
                    ),
                    Positioned(
                      left: 14,
                      right: 14,
                      bottom: 14,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(18)),
                        child: Row(children: [
                          Container(width: 30, height: 30, decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.20), shape: BoxShape.circle), child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 18)),
                          const SizedBox(width: 10),
                          Expanded(child: Text(template.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900))),
                        ]),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(color: const Color(0xFFF1F0FF), borderRadius: BorderRadius.circular(8)),
                    child: Text(template.category, style: const TextStyle(color: AppTheme.primaryColor, fontSize: 9, fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 8),
                  Text(template.description, style: const TextStyle(fontSize: 11, color: Color(0xFF5B6472), height: 1.35), maxLines: 3, overflow: TextOverflow.ellipsis),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolItem extends StatelessWidget {
  const _ToolItem({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: color.withValues(alpha: 0.18)),
            ),
            child: Icon(icon, color: color, size: 30),
          ),
          const SizedBox(height: 10),
          Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF111827)), maxLines: 2, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}

class _EffectChip extends StatelessWidget {
  const _EffectChip({
    required this.label,
    required this.icon,
    required this.gradient,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Gradient gradient;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 126,
        margin: const EdgeInsets.only(right: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 16, offset: const Offset(0, 8))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(width: 42, height: 42, decoration: BoxDecoration(gradient: gradient, borderRadius: BorderRadius.circular(14)), child: Icon(icon, color: Colors.white, size: 20)),
            const Spacer(),
            Text(label, style: const TextStyle(color: Color(0xFF111827), fontSize: 13, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            const Text('Tap to open', style: TextStyle(color: Color(0xFF667085), fontSize: 10.5, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}

class _TemplateData {
  const _TemplateData(
    this.title,
    this.category,
    this.duration,
    this.description,
    this.gradient,
    this.icon,
    this.filter,
    this.effect,
    this.canvasRatio,
  );
  final String title;
  final String category;
  final String duration;
  final String description;
  final Gradient gradient;
  final IconData icon;
  final String filter;
  final String effect;
  final String canvasRatio;
}

class _ToolData {
  const _ToolData(this.label, this.icon, this.color);
  final String label;
  final IconData icon;
  final Color color;
}

class _EffectData {
  const _EffectData(this.label, this.icon, this.gradient);
  final String label;
  final IconData icon;
  final Gradient gradient;
}