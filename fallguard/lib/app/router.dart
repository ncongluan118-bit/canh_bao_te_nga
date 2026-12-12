import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../features/onboarding/presentation/onboarding_screen.dart';
import '../features/onboarding/presentation/connection_screen.dart';
import '../features/auth/presentation/login_screen.dart';
import '../features/dashboard/presentation/dashboard_screen.dart';
import '../features/camera/presentation/camera_screen.dart';
import '../features/alerts/presentation/alerts_screen.dart';
import '../features/alerts/presentation/fall_alert_screen.dart';
import '../features/auth/data/auth_service.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/iot/presentation/iot_screen.dart';
import '../features/assistant/presentation/assistant_screen.dart';
import 'theme.dart';

class AppRoutes {
  AppRoutes._();
  static const splash = '/';
  static const login = '/login';
  static const connection = '/connection';
  static const home = '/home';
  static const camera = '/camera';
  static const iot = '/iot';
  static const assistant = '/assistant';
  static const alerts = '/alerts';
  static const fallAlert = '/fall-alert';
  static const settings = '/settings';
}

GoRouter createAppRouter({String initialLocation = AppRoutes.splash}) {
  return GoRouter(
    initialLocation: initialLocation,
    redirect: (context, state) {
      final loc = state.matchedLocation;
      final isPublic = loc == AppRoutes.splash || loc == AppRoutes.login;
      if (!AuthService().isAuthenticated && !isPublic) {
        return AppRoutes.login;
      }
      return null;
    },
    routes: [
    GoRoute(
      path: AppRoutes.splash,
      builder: (_, __) => const OnboardingScreen(),
    ),
    GoRoute(
      path: AppRoutes.login,
      builder: (_, __) => const LoginScreen(),
    ),
    GoRoute(
      path: AppRoutes.connection,
      builder: (_, __) => const ConnectionScreen(),
    ),
    GoRoute(
      path: AppRoutes.fallAlert,
      builder: (context, state) {
        final alertId = state.uri.queryParameters['alertId'];
        return FallAlertScreen(alertId: alertId);
      },
    ),
    GoRoute(
      path: AppRoutes.settings,
      builder: (_, __) => const SettingsScreen(),
    ),
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) {
        return _MainNavigationShell(navigationShell: navigationShell);
      },
      branches: [
        StatefulShellBranch(routes: [
          GoRoute(
            path: AppRoutes.home,
            builder: (_, __) => const DashboardScreen(),
          ),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: AppRoutes.camera,
            builder: (_, __) => const CameraScreen(),
          ),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: AppRoutes.iot,
            builder: (_, __) => const IotScreen(),
          ),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: AppRoutes.assistant,
            builder: (_, __) => const AssistantScreen(),
          ),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: AppRoutes.alerts,
            builder: (_, __) => const AlertsScreen(),
          ),
        ]),
      ],
    ),
  ],
  );
}

class _MainNavigationShell extends StatelessWidget {
  final StatefulNavigationShell navigationShell;

  const _MainNavigationShell({required this.navigationShell});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) {
          navigationShell.goBranch(
            index,
            initialLocation: index == navigationShell.currentIndex,
          );
        },
        indicatorColor: AppColors.teal.withValues(alpha: 0.18),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard, color: AppColors.teal),
            label: 'Tổng quan',
          ),
          NavigationDestination(
            icon: Icon(Icons.videocam_outlined),
            selectedIcon: Icon(Icons.videocam, color: AppColors.teal),
            label: 'Camera',
          ),
          NavigationDestination(
            icon: Icon(Icons.lightbulb_outline_rounded),
            selectedIcon: Icon(Icons.lightbulb_rounded, color: AppColors.teal),
            label: 'Thiết bị',
          ),
          NavigationDestination(
            icon: Icon(Icons.forum_outlined),
            selectedIcon: Icon(Icons.forum_rounded, color: AppColors.teal),
            label: 'Trợ lý',
          ),
          NavigationDestination(
            icon: Icon(Icons.notifications_outlined),
            selectedIcon: Icon(Icons.notifications, color: AppColors.teal),
            label: 'Cảnh báo',
          ),
        ],
      ),
    );
  }
}

final appRouter = createAppRouter();
