import 'dart:async';

import 'package:dge_app/app/dge_app.dart';
import 'package:dge_app/features/auth/domain/entities/auth_credentials.dart';
import 'package:dge_app/features/auth/domain/entities/auth_failure.dart';
import 'package:dge_app/features/auth/domain/entities/auth_session.dart';
import 'package:dge_app/features/auth/domain/repositories/auth_repository.dart';
import 'package:dge_app/features/auth/presentation/auth_controller.dart';
import 'package:dge_app/features/ecosystem/domain/ecosystem_repository.dart';
import 'package:dge_app/features/ecosystem/presentation/ecosystem_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _AuthRepository extends Mock implements AuthRepository;
class _CatalogRepository extends Mock implements EcosystemRepository;

void main() {
  setUpAll(() {
    registerFallbackValue(const AuthCredentials(email: '', password: ''));
  });

  testWidgets('signs in with the form values and signs out', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _AuthRepository();
    when(repository.getCurrentSession).thenAnswer((_) async => null);
    final login = Completer<AuthSession>();
    when(() => repository.login(any())).thenAnswer((_) => login.future);
    when(repository.logout).thenAnswer((_) async {});
    final catalog = _CatalogRepository();
    const service = CatalogService(
      id: 'service',
      providerId: 'provider',
      provider: 'Sam',
      name: 'Home cleaning',
      description: 'Weekly home cleaning',
      price: 180,
      upvotes: 4,
      categoryIds: ['clean'],
      reviews: [ServiceReview(5, 'Arrived on time')],
    );
    when(() => catalog.requestService('access', service))
        .thenAnswer((_) async {});
    when(() => catalog.ownedServices('access', 0)).thenAnswer(
      (_) async => const [
        (
          service: service,
          status: 'approved',
          type: 'physical',
          discount: false,
          discountPercent: 0,
        ),
      ],
    );
    final PostedJob job = (
      id: 'job',
      title: 'Office cleaning job',
      description: 'Clean an office suite.',
      status: 'open',
      category: 'Cleaning',
      minCents: 120000,
      maxCents: 250000,
      createdAt: DateTime.utc(2026, 11, 5),
      poster: 'organizer',
      image: null,
      bidCount: 2,
      paymentMethod: 'platform',
    );
    when(() => catalog.jobDetails('access', 'job'))
        .thenAnswer((_) async => job);
    when(() => catalog.bidServices('access')).thenAnswer(
      (_) async => const [
        (
          service: service,
          status: 'approved',
          type: 'physical',
          discount: false,
          discountPercent: 0,
        ),
      ],
    );
    const bid = (
      serviceId: 'service',
      cents: 175050,
      message: 'Available Monday.',
    );
    when(() => catalog.bidOnJob('access', 'job', bid)).thenAnswer((_) async {});
    when(
      () => catalog.jobs('access', (
        search: '',
        country: '',
        state: '',
        city: '',
        categoryId: null,
        mine: false,
        nearMe: false,
      )),
    ).thenAnswer((_) async => [job]);
    final JobSubmission delivered = (
      id: 'submission',
      text: 'Work delivered',
      createdAt: DateTime.utc(2026, 11, 6),
      images: const [],
      attachments: const [],
    );
    final JobContract contract = (
      id: 'contract',
      title: 'Contract cleaning',
      description: 'Cleaning services',
      status: 'held',
      amountCents: 12000,
      currency: 'NGN',
      paymentMethod: 'platform',
      payerId: 'client',
      payeeId: 'provider',
      provider: 'Sam',
      providerEmail: null,
      createdAt: DateTime.utc(2026, 11, 5),
      submissions: [delivered],
    );
    when(() => catalog.contracts('access')).thenAnswer((_) async => [contract]);
    when(() => catalog.contract('access', 'contract'))
        .thenAnswer((_) async => contract);
    when(() => catalog.currentUserId('access'))
        .thenAnswer((_) async => 'client');
    when(
      () => catalog.actOnContract('access', 'contract', EscrowAction.release),
    ).thenAnswer((_) async {});

    when(() => catalog.categories('access')).thenAnswer(
      (_) async => [
        const ServiceCategory(id: 'clean', name: 'Cleaning', count: 1),
      ],
    );
    when(
      () => catalog.services('access', (
        search: '',
        categoryId: null,
        offset: 0,
        type: null,
      )),
    ).thenAnswer((_) async => const [service]);
    when(
      () => catalog.services('access', (
        search: '',
        categoryId: 'clean',
        offset: 0,
        type: null,
      )),
    ).thenAnswer((_) async => const [service]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(repository),
          ecosystemRepositoryProvider.overrideWithValue(catalog),
        ],
        child: const DgeApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'sam@example.com');
    await tester.enterText(find.byType(TextField).at(1), 'test password');
    await tester.tap(find.text('Login'));
    await tester.pump();
    final spinner = tester.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(spinner.color, Colors.white);
    expect(find.text('Login').hitTestable(), findsNothing);
    login.complete(
      AuthSession(
        accessToken: 'access',
        refreshToken: 'refresh',
        expiresAt: DateTime.now().add(const Duration(minutes: 10)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final submitted =
        verify(() => repository.login(captureAny())).captured.single
            as AuthCredentials;
    expect(submitted.email, 'sam@example.com');
    expect(submitted.password, 'test password');
    expect(find.text('Login Successful!'), findsOneWidget);
    await tester.tap(find.text('Enter DGE SPACE'));
    await tester.pumpAndSettle();
    expect(find.text('Discover Services'), findsOneWidget);
    final navigation = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(navigation.selectedIndex, 0);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Cleaning'));
    await tester.pumpAndSettle();
    expect(find.text('Back to Ecosystem'), findsOneWidget);
    expect(find.text('1 service'), findsOneWidget);
    expect(find.byTooltip('Show service list'), findsOneWidget);
    verify(
      () => catalog.services('access', (
        search: '',
        categoryId: 'clean',
        offset: 0,
        type: null,
      )),
    ).called(1);
    await tester.ensureVisible(find.text('Home cleaning'));
    await tester.tap(find.text('Home cleaning'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Send request at listed price'));
    await tester.tap(find.text('Send request at listed price'));
    await tester.pumpAndSettle();
    expect(find.text('Request sent to Sam.'), findsOneWidget);
    verify(() => catalog.requestService('access', service)).called(1);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('My Jobs'));
    await tester.pumpAndSettle();
    expect(find.text('Create New Service'), findsOneWidget);

    await tester.tap(find.widgetWithText(NavigationDestination, 'Posted'));
    await tester.pumpAndSettle();
    expect(find.text('Job Board'), findsOneWidget);
    await tester.drag(find.byType(RefreshIndicator), const Offset(0, -500));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Office cleaning job'));
    await tester.tap(find.text('Office cleaning job'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Apply for This Job'));
    await tester.tap(find.text('Apply for This Job'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Select your approved service'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home cleaning').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Your bid price'),
      '1750.50',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Cover message (optional)'),
      'Available Monday.',
    );
    await tester.ensureVisible(find.text('Submit Bid'));
    await tester.tap(find.text('Submit Bid'));
    await tester.pumpAndSettle();
    verify(() => catalog.bidOnJob('access', 'job', bid)).called(1);
    expect(find.text('Bid submitted.'), findsOneWidget);

    await tester.tap(find.text('My Jobs'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Submitted'));
    await tester.tap(find.text('Submitted'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View Submission'));
    await tester.pumpAndSettle();
    expect(find.text('Submission Details'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ongoing Jobs'));
    await tester.tap(find.text('Ongoing Jobs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Workstream & Details'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Work delivered'));
    await tester.tap(find.text('Work delivered'));
    await tester.pumpAndSettle();
    expect(find.text('Submission Details'), findsOneWidget);
    await tester.ensureVisible(find.text('Approve & Release'));
    await tester.tap(find.text('Approve & Release'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    verify(
      () => catalog.actOnContract('access', 'contract', EscrowAction.release),
    ).called(1);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    verify(repository.logout).called(1);
    expect(find.text('Login Account'), findsOneWidget);
    final password = tester.widget<TextField>(find.byType(TextField).at(1));
    expect(password.controller?.text, isEmpty);
  });

  testWidgets('requests a reset link from the dedicated recovery screen', (
    tester,
  ) async {
    tester.binding.platformDispatcher.platformBrightnessTestValue =
        Brightness.dark;
    addTearDown(
      tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
    );
    final repository = _AuthRepository();
    when(repository.getCurrentSession).thenAnswer((_) async => null);
    when(() => repository.requestPasswordReset('sam@example.com'))
        .thenAnswer((_) async {});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(repository)],
        child: const DgeApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forgot Password?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'sam@example.com');
    await tester.ensureVisible(find.text('Send Reset Link  →'));
    await tester.tap(find.text('Send Reset Link  →'));
    await tester.pumpAndSettle();

    verify(() => repository.requestPasswordReset('sam@example.com')).called(1);
    expect(find.text('Check your email'), findsOneWidget);
    expect(find.text('sam@example.com'), findsOneWidget);
    await tester.tap(find.text('Back to Login'));
    await tester.pumpAndSettle();
    expect(find.text('Login Account'), findsOneWidget);
  });

  testWidgets('uses the email link token to reset the password', (
    tester,
  ) async {
    tester.binding.platformDispatcher.defaultRouteNameTestValue =
        'https://reset.example/reset-password?token=abc%2Bxyz';
    addTearDown(
      tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
    );
    final repository = _AuthRepository();
    when(repository.getCurrentSession).thenAnswer((_) async => null);
    when(
      () => repository.changePassword(password: 'Sample!123', token: 'abc+xyz'),
    ).thenAnswer((_) async {});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(repository)],
        child: const DgeApp(resetLinkHost: 'reset.example'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Sample!123');
    await tester.ensureVisible(find.byType(TextField).at(1));
    await tester.enterText(find.byType(TextField).at(1), 'Sample!123');
    await tester.ensureVisible(find.text('Reset Password  →'));
    await tester.tap(find.text('Reset Password  →'));
    await tester.pumpAndSettle();

    verify(
      () => repository.changePassword(password: 'Sample!123', token: 'abc+xyz'),
    ).called(1);
    expect(find.text('Password reset'), findsOneWidget);
  });

  testWidgets('shows the gold startup splash briefly before sign-in', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: DgeApp(showStartupSplash: true)),
    );
    const splash = ValueKey('startup-dge-logo');
    expect(find.byKey(splash), findsOneWidget);
    expect(find.text('Login').hitTestable(), findsNothing);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(splash), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byKey(splash), findsNothing);
    expect(find.text('Login').hitTestable(), findsOneWidget);
  });

  testWidgets('renders the authentication entry point', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: DgeApp()));

    expect(find.text('Login Account'), findsOneWidget);
  });

  testWidgets('registration keeps its controls reachable at 390 px', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const ProviderScope(child: DgeApp()));

    await tester.tap(find.text('Create Account'));
    await tester.pump();

    expect(find.text('Create Account'), findsWidgets);
    expect(find.text('Username'), findsOneWidget);
    final password = find.byType(TextField).at(2);
    await tester.enterText(password, 'a');
    await tester.pump();
    expect(find.text('Weak'), findsOneWidget);
    await tester.enterText(password, 'Strong123!');
    await tester.pump();
    expect(find.text('Strong'), findsOneWidget);
    expect(find.text('Referral Code (Optional)'), findsOneWidget);
    await tester.ensureVisible(find.text('Sign up with Google'));
    expect(find.text('Sign up with Google').hitTestable(), findsOneWidget);
  });

  testWidgets('offers password recovery from the failed sign-in drawer', (
    tester,
  ) async {
    final repository = _AuthRepository();
    when(repository.getCurrentSession).thenAnswer((_) async => null);
    when(() => repository.login(any())).thenThrow(
      const AuthFailure(
        'Private backend description',
        signInIssue: SignInIssue.credentials,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(repository)],
        child: const DgeApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'sam@example.com');
    await tester.enterText(find.byType(TextField).at(1), 'bad password');
    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();
    expect(find.text('Unable to Sign In'), findsOneWidget);
    expect(find.text('Check your login and password.'), findsOneWidget);
    expect(find.text('Private backend description'), findsNothing);
    await tester.tap(find.text('Reset Password'));
    await tester.pumpAndSettle();
    expect(find.text('sam@example.com'), findsOneWidget);
  });

  testWidgets('validates empty login fields', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: DgeApp()));

    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();

    expect(find.text('Unable to Sign In'), findsOneWidget);
    expect(find.text('Enter your login and password.'), findsOneWidget);
  });
}
