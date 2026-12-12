import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_core/firebase_core.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'core/constants/app_constants.dart';
import 'core/network/server_config_service.dart';
import 'core/notifications/notification_service.dart';
import 'features/auth/data/auth_service.dart';
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    debugPrint('Firebase initialization info: $e');
  }

  // Khôi phục phiên đăng nhập và cấu hình API ngay trước khi dựng UI
  // để khi chuyển đa nhiệm hoặc mở lại app không bị quay màn hình chờ
  final user = await AuthService().init();
  String initialRoute = AppRoutes.login;
  if (user != null) {
    final isConfigured = await AuthService().isCurrentUserConfigured();
    if (isConfigured) {
      await ServerConfigService().loadFromPrefs();
      initialRoute = AppRoutes.home;
    } else {
      initialRoute = AppRoutes.connection;
    }
  }

  runApp(ProviderScope(child: CanhBaoTeNgaApp(initialRoute: initialRoute)));
}

/// Gốc ứng dụng Cảnh báo té ngã (canh_bao_te_nga)
class CanhBaoTeNgaApp extends StatefulWidget {
  final String initialRoute;
  const CanhBaoTeNgaApp({super.key, this.initialRoute = AppRoutes.splash});

  @override
  State<CanhBaoTeNgaApp> createState() => _CanhBaoTeNgaAppState();
}

class _CanhBaoTeNgaAppState extends State<CanhBaoTeNgaApp>
    with WidgetsBindingObserver {
  ThemeMode _themeMode = ThemeMode.system;
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = createAppRouter(initialLocation: widget.initialRoute);
    NotificationService().init(_router);
    WidgetsBinding.instance.addObserver(this);
    _loadThemeMode();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ServerConfigService().loadFromPrefs();
    }
  }

  Future<void> _loadThemeMode() async {
    final prefs = await SharedPreferences.getInstance();
    final mode = prefs.getString(AppConstants.keyThemeMode) ?? 'system';
    setState(() {
      _themeMode = switch (mode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: buildLightTheme(),
      darkTheme: buildDarkTheme(),
      themeMode: _themeMode,
      routerConfig: _router,
    );
  }
}
