import '../entities/auth_credentials.dart';
import '../entities/auth_session.dart';

abstract interface class AuthRepository {
  Future<AuthSession> login(AuthCredentials credentials);

  Future<AuthSession> loginWithGoogle(
    String idToken, {
    required bool createAccount,
    String? referralCode,
  });

  Future<void> register({
    required String username,
    required String email,
    required String password,
    String? referralCode,
  });

  Future<void> requestPasswordReset(String email);

  Future<void> changePassword({
    required String password,
    required String token,
  });

  Future<void> logout();

  Future<AuthSession?> getCurrentSession();
}
