import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/network/dio_client.dart';
import 'config/app_environment.dart';
import '../features/auth/data/api_auth_repository.dart';
import '../features/auth/data/token_store.dart';
import '../features/auth/domain/repositories/auth_repository.dart';

Dio createApiClient(Ref ref, String baseUrl) {
  final dio = DgeDioClient().build(baseUrl);
  ref.onDispose(() => dio.close(force: true));
  return dio;
}

AuthRepository createAuthRepository(Dio dio) => ApiAuthRepository(
  dio,
  const SecureTokenStore(),
  usesGatewayCookie: AppEnvironmentConfig.isLocalWebGateway(
    Uri.tryParse(dio.options.baseUrl),
  ),
);
