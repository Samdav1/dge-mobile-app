import 'package:dge_app/features/auth/data/api_auth_repository.dart';
import 'package:dge_app/features/auth/data/token_store.dart';
import 'package:dge_app/features/auth/domain/entities/auth_credentials.dart';
import 'package:dge_app/features/auth/domain/entities/auth_failure.dart';
import 'package:dge_app/features/auth/domain/entities/auth_session.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Dio dio;
  late _MemoryTokenStore store;
  late ApiAuthRepository repository;
  late List<RequestOptions> requests;
  late Object? response;
  late int status;
  late Map<String, List<String>> headers;

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://backend.example/v1/'));
    addTearDown(dio.close);
    store = _MemoryTokenStore();
    repository = ApiAuthRepository(dio, store);
    requests = [];
    response = {
      'access_token': 'access',
      'refresh_token': 'refresh',
      'expires_in': 600,
    };
    status = 200;
    headers = {};
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          final result = Response<Object?>(
            requestOptions: options,
            data: response,
            statusCode: status,
            headers: Headers.fromMap(headers),
          );
          if (status == 200) {
            handler.resolve(result);
          } else {
            handler.reject(
              DioException.badResponse(
                statusCode: status,
                requestOptions: options,
                response: result,
              ),
            );
          }
        },
      ),
    );
  });

  const credentials = AuthCredentials(
    email: 'sam@example.com',
    password: ' p ',
  );

  test('submits form credentials and restores the saved session', () async {
    final session = await repository.login(credentials);
    expect(requests.single.uri.path, '/v1/auth/token');
    expect(requests.single.contentType, Headers.formUrlEncodedContentType);
    expect(requests.single.data, {
      'grant_type': 'password',
      'username': 'sam@example.com',
      'password': ' p ',
    });
    expect(session.accessToken, 'access');
    expect(session.refreshToken, 'refresh');
    expect(session.isExpired, isFalse);
    expect(await repository.getCurrentSession(), same(session));
    expect(requests, hasLength(1));
  });

  test('reads a native refresh token from the login cookie', () async {
    response = {'access_token': 'access', 'expires_in': 600};
    headers = {
      'set-cookie': ['refresh_token=native-refresh; HttpOnly; Secure; Path=/'],
    };

    final session = await repository.login(credentials);
    expect(session.refreshToken, 'native-refresh');
    expect(await repository.getCurrentSession(), same(session));
  });

  test(
    'Google signup exchanges the same credential for a refreshable login',
    () async {
      response = {'access_token': 'access', 'expires_in': 600};
      headers = {
        'set-cookie': [
          'refresh_token=native-refresh; HttpOnly; Secure; Path=/',
        ],
      };
      final session = await repository.loginWithGoogle(
        'google-credential',
        createAccount: true,
        referralCode: '  REF123  ',
      );
      expect(requests.map((request) => request.path), [
        'auth/signup/google/callback',
        'auth/login/google/callback',
      ]);
      expect(requests.first.queryParameters, {'referral_code': 'REF123'});
      expect(requests.last.queryParameters, isEmpty);
      for (final request in requests) {
        expect(request.data, {'id_token': 'google-credential'});
      }
      expect(session.refreshToken, 'native-refresh');
      expect(await repository.getCurrentSession(), same(session));
    },
  );

  test('restores and refreshes a gateway cookie session', () async {
    repository = ApiAuthRepository(dio, store, usesGatewayCookie: true);
    response = {
      'access_token': 'access',
      'expires_in': 600,
      'session_transport': 'cookie',
    };

    final session = await repository.login(credentials);
    expect(session.refreshToken, isNull);
    expect(await repository.getCurrentSession(), same(session));

    store.session = AuthSession(
      accessToken: session.accessToken,
      refreshToken: null,
      expiresAt: DateTime.utc(2000),
    );
    final refreshed = await repository.getCurrentSession();
    expect(refreshed?.accessToken, 'access');
    expect(requests.last.path, 'auth/refresh');
    expect(requests.last.queryParameters, isEmpty);

    await repository.logout();
    expect(requests.last.path, 'auth/logout');
    expect(requests.last.queryParameters, isEmpty);
    expect(await repository.getCurrentSession(), isNull);
  });

  test('refreshes an expired session and revokes the rotated token', () async {
    store.session = AuthSession(
      accessToken: 'old-access',
      refreshToken: 'old-refresh',
      expiresAt: DateTime.utc(2000),
    );
    expect(store.session!.isExpired, isTrue);

    final refreshed = await repository.getCurrentSession();
    expect(requests.single.uri.path, '/v1/auth/refresh');
    expect(requests.single.queryParameters['refresh_token'], 'old-refresh');
    expect(refreshed?.refreshToken, 'refresh');

    await repository.logout();
    expect(requests.last.uri.path, '/v1/auth/logout');
    expect(requests.last.queryParameters['refresh_token'], 'refresh');
    expect(await repository.getCurrentSession(), isNull);
  });

  test('does not accept an incomplete token response', () async {
    response = {'access_token': 'access'};
    await expectLater(
      repository.login(credentials),
      throwsA(isA<AuthFailure>()),
    );
    expect(store.session, isNull);
  });

  test('sends the reset token and new password as a PUT body', () async {
    await repository.changePassword(
      password: 'Sample!123',
      token: 'reset-value',
    );

    final request = requests.single;
    expect(request.uri.path, '/v1/auth/change_password');
    expect(request.method, 'PUT');
    expect(request.queryParameters, isEmpty);
    expect(request.data, {'password': 'Sample!123', 'token': 'reset-value'});
  });

  test('maps a backend rejection to a user-facing error', () async {
    status = 401;
    await expectLater(
      repository.login(credentials),
      throwsA(
        isA<AuthFailure>().having(
          (failure) => failure.message,
          'message',
          'Check your login and password.',
        ),
      ),
    );
  });

  test('classifies sign-in errors without exposing backend details', () async {
    for (final (code, detail, issue) in [
      (404, 'User not found', SignInIssue.credentials),
      (429, 'Rate limit internals', SignInIssue.throttled),
      (401, 'Invalid API Key', SignInIssue.service),
      (503, 'Private service details', SignInIssue.service),
    ]) {
      status = code;
      response = {'detail': detail};
      await expectLater(
        repository.login(credentials),
        throwsA(
          isA<AuthFailure>()
              .having((failure) => failure.signInIssue, 'issue', issue)
              .having((failure) => failure.message, 'message', issue.message),
        ),
      );
    }
  });

  test(
    'sends signup and reset requests using the backend field names',
    () async {
      await repository.register(
        username: 'sam',
        email: 'sam@example.com',
        password: 'password',
      );
      await repository.register(
        username: 'sam',
        email: 'sam@example.com',
        password: 'password',
        referralCode: ' DGE-LAGOS-88 ',
      );
      await repository.requestPasswordReset('sam@example.com');
      expect(requests.first.uri.path, '/v1/auth/user-signup');
      expect(requests.first.data, {
        'username': 'sam',
        'email': 'sam@example.com',
        'password': 'password',
        'referral_code': null,
      });
      expect((requests[1].data as Map)['referral_code'], 'DGE-LAGOS-88');
      expect(requests.last.uri.path, '/v1/auth/change_password_email');
      expect(requests.last.queryParameters, {'email': 'sam@example.com'});
    },
  );
}

class _MemoryTokenStore implements TokenStore {
  AuthSession? session;

  @override
  Future<void> save(AuthSession session) async => this.session = session;

  @override
  Future<AuthSession?> read() async => session;

  @override
  Future<void> clear() async => session = null;
}
