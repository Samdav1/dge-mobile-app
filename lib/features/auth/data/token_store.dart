import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/entities/auth_session.dart';

abstract interface class TokenStore {
  Future<void> save(AuthSession session);

  Future<AuthSession?> read();

  Future<void> clear();
}

class SecureTokenStore implements TokenStore {
  const SecureTokenStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(),
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  final FlutterSecureStorage _storage;

  static const _sessionKey = 'dge_session';
  static const _accessTokenKey = 'dge_access_token';
  static const _refreshTokenKey = 'dge_refresh_token';
  static const _expiryKey = 'dge_session_expiry';

  @override
  Future<void> save(AuthSession session) => _storage.write(
    key: _sessionKey,
    value: jsonEncode({
      'access_token': session.accessToken,
      'refresh_token': session.refreshToken,
      'expires_at': session.expiresAt.toUtc().toIso8601String(),
    }),
  );

  @override
  Future<AuthSession?> read() async {
    final record = await _storage.read(key: _sessionKey);
    if (record != null) {
      try {
        if (jsonDecode(record) case {
          'access_token': final String access,
          'refresh_token': final String? refresh,
          'expires_at': final String expiry,
        }) {
          return _parseSession(access, refresh, expiry);
        }
      } on FormatException {
        return null;
      }
      return null;
    }

    final values = await Future.wait([
      _storage.read(key: _accessTokenKey),
      _storage.read(key: _refreshTokenKey),
      _storage.read(key: _expiryKey),
    ]);
    final refresh = values[1];
    if (refresh == null || refresh.isEmpty) return null;
    return _parseSession(values[0], refresh, values[2]);
  }

  AuthSession? _parseSession(String? access, String? refresh, String? expiry) {
    if (access == null || access.isEmpty || expiry == null) {
      return null;
    }
    final expiresAt = DateTime.tryParse(expiry);
    if (expiresAt == null) return null;
    return AuthSession(
      accessToken: access,
      refreshToken: refresh,
      expiresAt: expiresAt,
    );
  }

  @override
  Future<void> clear() async {
    // Remove the legacy keys before deleting the current record.
    await Future.wait([
      _storage.delete(key: _accessTokenKey),
      _storage.delete(key: _refreshTokenKey),
      _storage.delete(key: _expiryKey),
    ]);
    await _storage.delete(key: _sessionKey);
  }
}
