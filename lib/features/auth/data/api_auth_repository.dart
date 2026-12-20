import 'dart:convert';

import 'package:dio/dio.dart';

import '../domain/entities/auth_credentials.dart';
import '../domain/entities/auth_failure.dart';
import '../domain/entities/auth_session.dart';
import '../domain/repositories/auth_repository.dart';
import 'token_store.dart';

class ApiAuthRepository implements AuthRepository {
  ApiAuthRepository(this._dio, this._store, {this.usesGatewayCookie = false});

  final Dio _dio;
  final TokenStore _store;
  final bool usesGatewayCookie;

  @override
  Future<AuthSession> login(AuthCredentials credentials) async {
    final body = await _post(
      'auth/token',
      data: {
        'grant_type': 'password',
        'username': credentials.email,
        'password': credentials.password,
      },
      contentType: Headers.formUrlEncodedContentType,
    );
    return await _saveSession(body);
  }

  @override
  Future<AuthSession> loginWithGoogle(
    String idToken, {
    required bool createAccount,
    String? referralCode,
  }) async {
    final credential = {'id_token': idToken};
    if (createAccount) {
      final code = referralCode?.trim();
      await _post(
        'auth/signup/google/callback',
        query: {if (code != null && code.isNotEmpty) 'referral_code': code},
        data: credential,
      );
    }
    try {
      return await _saveSession(
        await _post('auth/login/google/callback', data: credential),
      );
    } on AuthFailure {
      if (!createAccount) rethrow;
      throw const AuthFailure(
        'Account created. Switch to Login and continue with Google.',
      );
    }
  }

  @override
  Future<void> register({
    required String username,
    required String email,
    required String password,
    String? referralCode,
  }) async {
    final code = referralCode?.trim();
    await _post(
      'auth/user-signup',
      data: {
        'username': username,
        'email': email,
        'password': password,
        'referral_code': code == null || code.isEmpty ? null : code,
      },
    );
  }

  @override
  Future<void> requestPasswordReset(String email) async {
    await _post('auth/change_password_email', query: {'email': email});
  }

  @override
  Future<void> changePassword({
    required String password,
    required String token,
  }) async {
    await _post(
      'auth/change_password',
      method: 'PUT',
      data: {'password': password, 'token': token},
    );
  }

  @override
  Future<AuthSession?> getCurrentSession() async {
    final session = await _store.read();
    if (session == null) return null;
    if (session.refreshToken == null && !usesGatewayCookie) {
      await _store.clear();
      return null;
    }
    if (!session.isExpired) return session;

    try {
      return await _saveSession(
        await _post(
          'auth/refresh',
          query: {'refresh_token': ?session.refreshToken},
        ),
      );
    } on _RevokedSession {
      await _store.clear();
      return null;
    }
  }

  @override
  Future<void> logout() async {
    final session = await _store.read();
    if (session != null) {
      try {
        await _post(
          'auth/logout',
          query: {'refresh_token': ?session.refreshToken},
        );
      } on _RevokedSession {
        // The server has already rejected this session.
      }
    }
    await _store.clear();
  }

  Future<Response<Object?>> _post(
    String path, {
    Map<String, Object?>? data,
    Map<String, String>? query,
    String? contentType,
    String method = 'POST',
  }) async {
    if (_dio.options.baseUrl.isEmpty) {
      throw const AuthFailure('Authentication is unavailable on this build.');
    }
    try {
      final response = await _dio.request<Object?>(
        path,
        data: data,
        queryParameters: query,
        options: Options(method: method, contentType: contentType),
      );
      return response;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (path == 'auth/token') {
        final issue = _signInIssue(error);
        throw AuthFailure(issue.message, signInIssue: issue);
      }
      if ((status == 401 && path == 'auth/refresh') ||
          ((status == 401 || status == 404) && path == 'auth/logout')) {
        throw const _RevokedSession();
      }
      if (path == 'auth/change_password_email' && status == 404) {
        return error.response!;
      }
      final message = switch (status) {
        404 when path == 'auth/login/google/callback' =>
          'This Google account hasn’t registered with DGE. Sign up first.',
        409 when path == 'auth/signup/google/callback' => 'This Google account is already registered. Use Continue with Google.',
        400 || 401 || 403 || 404 || 410 || 422
            when path == 'auth/change_password' =>
          'This reset link may be invalid or expired. Request a new link.',
        400 || 422 => 'Check the details you entered and try again.',
        409 => 'An account with these details already exists.',
        423 || 429 => 'Too many attempts. Wait before trying again.',
        _ => 'Authentication is unavailable. Please try again.',
      };
      throw AuthFailure(message);
    }
  }

  SignInIssue _signInIssue(DioException error) {
    final response = error.response;
    if (response?.data case {'detail': 'Invalid API Key'}) {
      return SignInIssue.service;
    }
    if (response?.data case {'detail': 'User not found'}
        when response?.statusCode == 404) {
      return SignInIssue.credentials;
    }
    return switch (response?.statusCode) {
      400 || 422 => SignInIssue.invalidInput,
      401 => SignInIssue.credentials,
      403 => SignInIssue.restricted,
      423 || 429 => SignInIssue.throttled,
      null
          when const {
            DioExceptionType.connectionError,
            DioExceptionType.connectionTimeout,
            DioExceptionType.sendTimeout,
            DioExceptionType.receiveTimeout,
          }.contains(error.type) =>
        SignInIssue.offline,
      _ => SignInIssue.service,
    };
  }

  Future<AuthSession> _saveSession(Response<Object?> response) async {
    final body = response.data;
    if (body case {'access_token': final String access}
        when access.isNotEmpty) {
      final fields = body as Map;
      final refresh = usesGatewayCookie
          ? null
          : _refreshToken(fields['refresh_token'], response.headers);
      if (refresh == null &&
          (!usesGatewayCookie || fields['session_transport'] != 'cookie')) {
        throw const AuthFailure('The server did not establish a session.');
      }
      final expiresIn = fields['expires_in'];
      final now = DateTime.now().toUtc();
      final expiry = expiresIn is int && expiresIn > 0 && expiresIn < 31536000
          ? now.add(Duration(seconds: expiresIn))
          : _jwtExpiry(access);
      if (expiry != null && expiry.isAfter(now)) {
        final session = AuthSession(
          accessToken: access,
          refreshToken: refresh,
          expiresAt: expiry,
        );
        await _store.save(session);
        return session;
      }
    }
    throw const AuthFailure('The server returned an invalid session.');
  }

  String? _refreshToken(Object? bodyValue, Headers headers) {
    if (bodyValue is String && bodyValue.isNotEmpty) return bodyValue;
    for (final cookie in headers['set-cookie'] ?? const <String>[]) {
      final match = RegExp('^refresh_token=([^;]+)').firstMatch(cookie);
      if (match != null) return match[1];
    }
    return null;
  }

  DateTime? _jwtExpiry(String token) {
    final segments = token.split('.');
    if (segments.length != 3) return null;
    try {
      final claims = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(segments[1]))),
      );
      if (claims case {'exp': final int seconds}
          when seconds > 0 && seconds < 253402300800) {
        return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

class _RevokedSession implements Exception {
  const _RevokedSession();
}
