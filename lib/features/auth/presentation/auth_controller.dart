import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/google_identity.dart';
import '../domain/entities/auth_credentials.dart';
import '../domain/entities/auth_failure.dart';
import '../domain/repositories/auth_repository.dart';
import 'auth_state.dart';

class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() => const AuthState();

  void switchMode(AuthMode mode) {
    if (state.isSubmitting) return;
    state = state.copyWith(
      mode: mode,
      isPasswordVisible: false,
      isConfirmPasswordVisible: false,
    );
  }

  void togglePasswordVisibility() {
    state = state.copyWith(isPasswordVisible: !state.isPasswordVisible);
  }

  void toggleConfirmPasswordVisibility() {
    state = state.copyWith(
      isConfirmPasswordVisible: !state.isConfirmPasswordVisible,
    );
  }

  void setTermsAgreement({required bool value}) {
    state = state.copyWith(agreedToTerms: value);
  }

  AuthRepository get _repository => ref.read(authRepositoryProvider);

  Future<void> restore() => _submit(() async {
    final session = await _repository.getCurrentSession();
    if (ref.mounted) state = state.copyWith(session: session);
  });

  Future<SignInIssue?> login(String identifier, String password) async {
    SignInIssue? issue;
    await _submit(
      () async {
        if (identifier.trim().isEmpty || password.isEmpty) {
          throw AuthFailure(
            SignInIssue.invalidInput.message,
            signInIssue: SignInIssue.invalidInput,
          );
        }
        final session = await _repository.login(
          AuthCredentials(email: identifier.trim(), password: password),
        );
        if (ref.mounted) state = state.copyWith(session: session);
      },
      onFailure: (failure) =>
          issue = failure.signInIssue ?? SignInIssue.service,
    );
    return issue;
  }

  Future<String?> continueWithGoogle({String? referralCode}) async {
    String? email;
    await _submit(() async {
      final createAccount = state.mode == AuthMode.register;
      if (createAccount && !state.agreedToTerms) {
        throw const AuthFailure('Accept the terms to create your account.');
      }
      final credential = await ref.read(googleIdentityProvider)();
      if (!ref.mounted || credential == null) return;
      final session = await _repository.loginWithGoogle(
        credential.idToken,
        createAccount: createAccount,
        referralCode: createAccount ? referralCode : null,
      );
      if (ref.mounted) {
        email = credential.email;
        state = state.copyWith(session: session);
      }
    });
    return email;
  }

  Future<void> register({
    required String username,
    required String email,
    required String password,
    required String confirmation,
    String? referralCode,
  }) => _submit(() async {
    final address = email.trim();
    if (username.trim().isEmpty || !_validEmail(address) || password.isEmpty) {
      throw const AuthFailure('Enter a username, email address and password.');
    }
    if (password != confirmation) {
      throw const AuthFailure('The passwords do not match.');
    }
    if (!state.agreedToTerms) {
      throw const AuthFailure('Accept the terms to create your account.');
    }
    await _repository.register(
      username: username.trim(),
      email: address,
      password: password,
      referralCode: referralCode,
    );
    if (ref.mounted) {
      state = const AuthState(
        isSubmitting: true,
        message: 'Account created. You can now sign in.',
      );
    }
  });

  Future<void> logout() => _submit(() async {
    await _repository.logout();
    if (ref.mounted) state = state.copyWith(clearSession: true);
  });

  bool _validEmail(String email) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);

  Future<void> _submit(
    Future<void> Function() action, {
    void Function(AuthFailure)? onFailure,
  }) async {
    if (state.isSubmitting) return;
    state = state.copyWith(isSubmitting: true);
    try {
      await action();
    } on AuthFailure catch (error) {
      if (!ref.mounted) return;
      if (onFailure != null) {
        onFailure(error);
      } else {
        state = state.copyWith(message: error.message);
      }
    } on Exception {
      if (!ref.mounted) return;
      const failure = AuthFailure('Could not complete the request. Try again.');
      if (onFailure != null) {
        onFailure(failure);
      } else {
        state = state.copyWith(message: failure.message);
      }
    } finally {
      if (ref.mounted) {
        state = state.copyWith(isSubmitting: false, message: state.message);
      }
    }
  }
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) =>
      throw const AuthFailure('Authentication is unavailable on this build.'),
);

final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);
