import '../domain/entities/auth_session.dart';

enum AuthMode { login, register }

class AuthState {
  const AuthState({
    this.mode = AuthMode.login,
    this.isPasswordVisible = false,
    this.isConfirmPasswordVisible = false,
    this.agreedToTerms = false,
    this.message,
    this.session,
    this.isSubmitting = false,
  });

  final AuthMode mode;
  final bool isPasswordVisible;
  final bool isConfirmPasswordVisible;
  final bool agreedToTerms;
  final String? message;
  final AuthSession? session;
  final bool isSubmitting;

  AuthState copyWith({
    AuthMode? mode,
    bool? isPasswordVisible,
    bool? isConfirmPasswordVisible,
    bool? agreedToTerms,
    String? message,
    AuthSession? session,
    bool clearSession = false,
    bool? isSubmitting,
  }) {
    return AuthState(
      mode: mode ?? this.mode,
      isPasswordVisible: isPasswordVisible ?? this.isPasswordVisible,
      isConfirmPasswordVisible:
          isConfirmPasswordVisible ?? this.isConfirmPasswordVisible,
      agreedToTerms: agreedToTerms ?? this.agreedToTerms,
      message: message,
      session: clearSession ? null : session ?? this.session,
      isSubmitting: isSubmitting ?? this.isSubmitting,
    );
  }
}
