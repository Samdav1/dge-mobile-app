import 'package:dge_app/features/auth/presentation/auth_controller.dart';
import 'package:dge_app/features/auth/presentation/auth_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('auth controller switches modes', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    container
        .read(authControllerProvider.notifier)
        .switchMode(AuthMode.register);

    expect(container.read(authControllerProvider).mode, AuthMode.register);
  });

  test('auth controller toggles password visibility', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    container.read(authControllerProvider.notifier).togglePasswordVisibility();

    expect(container.read(authControllerProvider).isPasswordVisible, isTrue);
  });

  test('auth controller records terms agreement', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    container
        .read(authControllerProvider.notifier)
        .setTermsAgreement(value: true);

    expect(container.read(authControllerProvider).agreedToTerms, isTrue);
  });
}
