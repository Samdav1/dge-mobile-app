import 'dart:async';

import 'package:dge_app/features/auth/data/google_identity.dart';
import 'package:dge_app/features/auth/domain/entities/auth_session.dart';
import 'package:dge_app/features/auth/domain/repositories/auth_repository.dart';
import 'package:dge_app/features/auth/presentation/auth_controller.dart';
import 'package:dge_app/features/auth/presentation/pages/auth_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _Auth extends Mock implements AuthRepository;

void main() {
  for (final register in [false, true]) {
    testWidgets(
      'Google ${register ? 'signup' : 'login'} shows loading and signs in',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final auth = _Auth();
        final credential = Completer<GoogleCredential?>();
        when(auth.getCurrentSession).thenAnswer((_) async => null);
        when(
          () => auth.loginWithGoogle(
            'google-credential',
            createAccount: register,
            referralCode: register ? '' : null,
          ),
        ).thenAnswer(
          (_) async => AuthSession(
            accessToken: 'access',
            refreshToken: 'refresh',
            expiresAt: DateTime.now().add(const Duration(hours: 1)),
          ),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(auth),
              googleIdentityProvider.overrideWithValue(() => credential.future),
            ],
            child: const MaterialApp(home: AuthPage()),
          ),
        );
        await tester.pumpAndSettle();
        if (register) {
          await tester.tap(find.text('Create Account'));
          await tester.pumpAndSettle();
          final checkbox = find.byType(Checkbox);
          await tester.ensureVisible(checkbox);
          await tester.pumpAndSettle();
          await tester.tap(checkbox);
          await tester.pumpAndSettle();
        }
        final label = register ? 'Sign up with Google' : 'Continue with Google';
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pump();
        expect(find.bySemanticsLabel('Loading $label'), findsOneWidget);
        credential.complete((
          idToken: 'google-credential',
          email: 'user@example.test',
        ));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Login Successful!'), findsOneWidget);
        expect(find.text('user@example.test'), findsOneWidget);
        verify(
          () => auth.loginWithGoogle(
            'google-credential',
            createAccount: register,
            referralCode: register ? '' : null,
          ),
        ).called(1);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }
}
