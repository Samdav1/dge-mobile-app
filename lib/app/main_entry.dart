import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../features/auth/presentation/auth_controller.dart';
import '../features/ecosystem/data/api_ecosystem_repository.dart';
import '../features/ecosystem/presentation/ecosystem_providers.dart';
import '../features/workspace/data/google_ride_maps.dart';
import '../features/workspace/presentation/workspace_ui.dart';
import 'auth_dependencies.dart';
import 'config/app_environment.dart';
import 'dge_app.dart';
import '../core/security/runtime_security.dart';

Future<void> bootstrap(AppEnvironment environment) async {
  final clientProvider = Provider<Dio>(
    (ref) =>
        createApiClient(ref, AppEnvironmentConfig.resolveBaseUrl(environment)),
  );
  WidgetsFlutterBinding.ensureInitialized();
  await const RuntimeSecurity().start(environment);
  await initializeGoogleRideMaps();

  await SentryFlutter.init(
    (options) {
      options
        ..dsn = AppEnvironmentConfig.sentryDsn
        ..environment = environment.name
        ..attachStacktrace = true
        ..sendDefaultPii = false;
    },
    appRunner: () => runApp(
      ProviderScope(
        overrides: [
          workspaceDioProvider.overrideWith((ref) => ref.watch(clientProvider)),
          authRepositoryProvider.overrideWith(
            (ref) => createAuthRepository(ref.watch(clientProvider)),
          ),
          ecosystemRepositoryProvider.overrideWith(
            (ref) => ApiEcosystemRepository(ref.watch(clientProvider)),
          ),
        ],
        child: const DgeApp(
          showStartupSplash: true,
          resetLinkHost: String.fromEnvironment('DGE_RESET_LINK_HOST'),
        ),
      ),
    ),
  );
}
