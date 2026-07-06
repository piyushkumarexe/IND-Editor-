import 'package:flutter/material.dart';

import '../../features/auth/presentation/forgot_password_screen.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/signup_screen.dart';
import '../../features/editor/presentation/editor_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/profile/presentation/profile_screen.dart';
import '../../features/projects/presentation/new_project_screen.dart';
import '../../features/projects/presentation/projects_screen.dart';
import '../../features/settings/presentation/privacy_policy_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/settings/presentation/terms_screen.dart';
import '../../features/splash/presentation/splash_screen.dart';
import '../widgets/state_views.dart';

class AppRoutes {
  static const String splash = '/';
  static const String login = '/login';
  static const String signup = '/signup';
  static const String forgotPassword = '/forgot-password';
  static const String home = '/home';
  static const String profile = '/profile';
  static const String settings = '/settings';
  static const String privacyPolicy = '/privacy-policy';
  static const String terms = '/terms';
  static const String projects = '/projects';
  static const String newProject = '/new-project';
  static const String editor = '/editor';

  static Route<dynamic> generateRoute(RouteSettings routeSettings) {
    final Widget page = switch (routeSettings.name) {
      AppRoutes.splash => const SplashScreen(),
      AppRoutes.login => const LoginScreen(),
      AppRoutes.signup => const SignupScreen(),
      AppRoutes.forgotPassword => const ForgotPasswordScreen(),
      AppRoutes.home => const HomeScreen(),
      AppRoutes.profile => const ProfileScreen(),
      AppRoutes.settings => const SettingsScreen(),
      AppRoutes.privacyPolicy => const PrivacyPolicyScreen(),
      AppRoutes.terms => const TermsScreen(),
      AppRoutes.projects => const ProjectsScreen(),
      AppRoutes.newProject => const NewProjectScreen(),
      AppRoutes.editor => _buildEditorRoute(routeSettings.arguments),
      _ => _MissingRouteScreen(routeName: routeSettings.name ?? 'unknown'),
    };

    return _FadeSlideRoute(
      settings: routeSettings,
      builder: (_) => page,
    );
  }

  static Widget _buildEditorRoute(Object? arguments) {
    if (arguments is! Map) {
      return const _RouteArgumentErrorScreen(
        message: 'Editor route requires a projectId argument.',
      );
    }

    final projectId = arguments['projectId'];
    if (projectId is! String || projectId.trim().isEmpty) {
      return const _RouteArgumentErrorScreen(
        message: 'Project ID is missing. Go back and open the project again.',
      );
    }

    final initialTool = arguments['initialTool']?.toString();
    final canvasRatio = arguments['canvasRatio']?.toString();
    final initialImportPath = arguments['initialImportPath']?.toString();
    final initialImportType = arguments['initialImportType']?.toString();
    final initialImportName = arguments['initialImportName']?.toString();

    return EditorScreen(
      projectId: projectId.trim(),
      initialTool: initialTool,
      canvasRatio: canvasRatio,
      initialImportPath: initialImportPath,
      initialImportType: initialImportType,
      initialImportName: initialImportName,
    );
  }
}

class _FadeSlideRoute<T> extends PageRouteBuilder<T> {
  final WidgetBuilder builder;

  _FadeSlideRoute({super.settings, required this.builder})
      : super(
          transitionDuration: const Duration(milliseconds: 320),
          reverseTransitionDuration: const Duration(milliseconds: 260),
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            const begin = Offset(0.06, 0.0);
            const end = Offset.zero;
            final curve = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            );
            final offsetAnimation = Tween(begin: begin, end: end).animate(curve);
            final fadeAnimation = Tween(begin: 0.0, end: 1.0).animate(curve);
            return FadeTransition(
              opacity: fadeAnimation,
              child: SlideTransition(position: offsetAnimation, child: child),
            );
          },
        );
}

class _MissingRouteScreen extends StatelessWidget {
  const _MissingRouteScreen({required this.routeName});

  final String routeName;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Page not found')),
      body: ErrorStateView(
        title: 'Page not found',
        message: 'No screen is registered for route "$routeName".',
        onRetry: () => Navigator.of(context).pushNamedAndRemoveUntil(
          AppRoutes.home,
          (route) => false,
        ),
        retryLabel: 'Go home',
      ),
    );
  }
}

class _RouteArgumentErrorScreen extends StatelessWidget {
  const _RouteArgumentErrorScreen({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Unable to open')),
      body: ErrorStateView(
        title: 'Unable to open editor',
        message: message,
        onRetry: () => Navigator.of(context).maybePop(),
        retryLabel: 'Go back',
      ),
    );
  }
}
