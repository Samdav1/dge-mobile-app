import 'package:flutter/foundation.dart';

enum AppEnvironment { dev, staging, prod }

abstract final class AppEnvironmentConfig {
  static const _environmentName = String.fromEnvironment('APP_ENV');
  static const _apiBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const publicApiKey = String.fromEnvironment('DGE_PUBLIC_API_KEY');
  static const primaryTlsPin = String.fromEnvironment('TLS_PIN_PRIMARY');
  static const backupTlsPin = String.fromEnvironment('TLS_PIN_BACKUP');
  static const sentryDsn = String.fromEnvironment('SENTRY_DSN');
  static const raspWatcherEmail = String.fromEnvironment('RASP_WATCHER_EMAIL');
  static const androidSigningHash = String.fromEnvironment(
    'ANDROID_SIGNING_HASH',
  );
  static const iosBundleId = String.fromEnvironment('IOS_BUNDLE_ID');
  static const iosTeamId = String.fromEnvironment('IOS_TEAM_ID');

  static String resolveBaseUrl(AppEnvironment environment) {
    if (_environmentName.isNotEmpty && _environmentName != environment.name) {
      return '';
    }
    final url = Uri.tryParse(_apiBaseUrl);
    if (url == null ||
        (url.scheme != 'https' &&
            (environment != AppEnvironment.dev || !isLocalWebGateway(url))) ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment) {
      return '';
    }
    if (environment == AppEnvironment.prod &&
        (!_validPin(primaryTlsPin) ||
            !_validPin(backupTlsPin) ||
            primaryTlsPin.replaceAll(':', '').toLowerCase() ==
                backupTlsPin.replaceAll(':', '').toLowerCase())) {
      return '';
    }
    return url.toString().endsWith('/') ? url.toString() : '$url/';
  }

  static bool isLocalWebGateway(Uri? url) =>
      kIsWeb &&
      url != null &&
      url.scheme == 'http' &&
      url.host == '127.0.0.1' &&
      url.origin == Uri.base.origin &&
      url.path == '/backend/';

  static bool _validPin(String pin) =>
      RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(pin.replaceAll(':', ''));
}
