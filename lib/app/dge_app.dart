import 'package:material_ui/material_ui.dart';

import '../features/auth/presentation/pages/auth_page.dart';
import '../features/auth/presentation/pages/password_recovery_page.dart';
import '../features/workspace/presentation/voice_call_drawer.dart';
import 'startup_splash.dart';
import 'theme/app_theme.dart';

class DgeApp extends StatefulWidget {
  const DgeApp({
    super.key,
    this.resetLinkHost = '',
    this.showStartupSplash = false,
  });

  final String resetLinkHost;
  final bool showStartupSplash;

  @override
  State<DgeApp> createState() => _DgeAppState();
}

class _DgeAppState extends State<DgeApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  Route<void>? _recoveryRoute(RouteSettings settings) {
    final uri = Uri.tryParse(settings.name ?? '');
    if (uri == null ||
        uri.path != '/reset-password' ||
        (uri.hasScheme &&
            (uri.scheme != 'https' ||
                widget.resetLinkHost.isEmpty ||
                uri.host != widget.resetLinkHost ||
                uri.userInfo.isNotEmpty ||
                uri.port != 443)) ||
        (!uri.hasScheme && uri.hasAuthority)) {
      return null;
    }
    final tokens = uri.queryParametersAll['token'];
    final token = tokens?.length == 1 && tokens!.single.trim().isNotEmpty
        ? tokens.single
        : null;
    return MaterialPageRoute<void>(
      settings: const RouteSettings(name: '/reset-password'),
      builder: (_) => PasswordRecoveryPage(token: token),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'DGE',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      builder: (context, child) => VoiceCallHost(
        navigatorKey: _navigatorKey,
        child: widget.showStartupSplash ? StartupSplash(child: child!) : child!,
      ),
      onGenerateRoute: _recoveryRoute,
      onGenerateInitialRoutes: (routeName) => [
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/'),
          builder: (_) => const AuthPage(),
        ),
        ?_recoveryRoute(RouteSettings(name: routeName)),
      ],
    );
  }
}
