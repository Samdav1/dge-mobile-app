import 'package:freerasp/freerasp.dart';

import '../../app/config/app_environment.dart';

class RuntimeSecurity {
  const RuntimeSecurity();

  Future<void> start(AppEnvironment environment) async {
    if (AppEnvironmentConfig.raspWatcherEmail.isEmpty) {
      return;
    }

    final androidConfig = AppEnvironmentConfig.androidSigningHash.isEmpty
        ? null
        : AndroidConfig(
            packageName: environment == AppEnvironment.prod
                ? 'com.dge.app'
                : 'com.dge.app.${environment.name}',
            certificateHashes: [AppEnvironmentConfig.androidSigningHash],
          );
    final iosConfig =
        AppEnvironmentConfig.iosBundleId.isEmpty ||
            AppEnvironmentConfig.iosTeamId.isEmpty
        ? null
        : IOSConfig(
            appBundleIds: [AppEnvironmentConfig.iosBundleId],
            appTeamId: AppEnvironmentConfig.iosTeamId,
          );

    if (androidConfig == null && iosConfig == null) return;

    await Talsec.instance.start(
      TalsecConfig(
        watcherMail: AppEnvironmentConfig.raspWatcherEmail,
        isProd: environment == AppEnvironment.prod,
        killOnBypass: false,
        androidConfig: androidConfig,
        iosConfig: iosConfig,
      ),
    );
  }
}
