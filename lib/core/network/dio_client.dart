import 'package:dio/dio.dart';
import 'package:http_certificate_pinning/http_certificate_pinning.dart';

import '../../app/config/app_environment.dart';

class DgeDioClient {
  Dio build(String baseUrl) {
    final dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
        sendTimeout: const Duration(seconds: 30),
        followRedirects: false,
        headers: {
          'Accept': 'application/json',
          if (AppEnvironmentConfig.publicApiKey.isNotEmpty)
            'X-API-KEY': AppEnvironmentConfig.publicApiKey,
        },
      ),
    );
    final pins =
        [AppEnvironmentConfig.primaryTlsPin, AppEnvironmentConfig.backupTlsPin]
            .where((pin) => pin.isNotEmpty)
            .map((pin) => pin.replaceAll(':', ''))
            .toList(growable: false);
    if (pins.isNotEmpty) {
      dio.interceptors.add(
        CertificatePinningInterceptor(
          allowedSHAFingerprints: pins,
          timeout: 15,
        ),
      );
    }
    return dio;
  }
}
