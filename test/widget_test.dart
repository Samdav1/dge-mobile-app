import 'dart:async';

import 'package:dge_app/app/dge_app.dart';
import 'package:dge_app/core/widgets/dge_app_bar.dart';
import 'package:dge_app/core/widgets/dge_input.dart';
import 'package:dge_app/features/auth/domain/entities/auth_credentials.dart';
import 'package:dge_app/features/auth/domain/entities/auth_failure.dart';
import 'package:dge_app/features/auth/domain/entities/auth_session.dart';
import 'package:dge_app/features/auth/domain/repositories/auth_repository.dart';
import 'package:dge_app/features/auth/presentation/auth_controller.dart';
import 'package:dge_app/features/auth/presentation/pages/sign_in_feedback.dart';
import 'package:dge_app/features/ecosystem/domain/ecosystem_repository.dart';
import 'package:dge_app/features/ecosystem/presentation/account_page.dart';
import 'package:dge_app/features/ecosystem/presentation/ecosystem_providers.dart';
import 'package:dge_app/features/ecosystem/presentation/listing_image_field.dart';
import 'package:dge_app/features/ecosystem/presentation/post_job_drawer.dart';
import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dge_app/features/workspace/presentation/workspace_ui.dart';
import 'package:dio/dio.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _AuthRepository extends Mock implements AuthRepository;
class _CatalogRepository extends Mock implements EcosystemRepository;

void main() {
  setUpAll(() {
    registerFallbackValue(const AuthCredentials(email: '', password: ''));
    registerFallbackValue((
      filename: 'cover.png',
      mimeType: 'image/png',
      length: 0,
      openRead: () => const Stream<List<int>>.empty(),
    ));
  });

  testWidgets('signs in with the form values and signs out', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final repository = _AuthRepository();
    when(repository.getCurrentSession).thenAnswer((_) async => null);
    final login = Completer<AuthSession>();
    when(() => repository.login(any())).thenAnswer((_) => login.future);
    when(repository.logout).thenAnswer((_) async {});
    final catalog = _CatalogRepository();
    final workspace = Dio(BaseOptions(baseUrl: 'https://example.test/'));
    addTearDown(workspace.close);
    RequestOptions? pointsPurchase;
    var verificationEmails = 0;
    workspace.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == 'points/buy/wallet') pointsPurchase = options;
          if (options.path == 'users/send_email_token' &&
              options.method == 'POST') {
            verificationEmails++;
          }
          handler.resolve(
            Response<Object?>(
              requestOptions: options,
              data: switch (options.path) {
                'users/me' => {
                  'username': 'samdav',
                  'email': 'sam@example.com',
                  'email_verified': false,
                  'status': 'active',
                  'country': 'Nigeria',
                  'state': 'Lagos',
                  'city': 'Ikeja',
                },
                'points/me' => {
                  'balance': pointsPurchase == null ? 6 : 16,
                  'rate_per_point': 100,
                  'wallet_balance_naira': pointsPurchase == null ? 5000 : 4000,
                  'equivalent_naira': pointsPurchase == null ? 600 : 1600,
                  'min_purchase_points': 1,
                  'signup_bonus_points': 10,
                  'transactions': [
                    {
                      'points': 2,
                      'type': 'spend',
                      'status': 'successful',
                      'description': 'Completed Ride Trip #5b0a',
                    },
                    {
                      'points': 10,
                      'type': 'signup_bonus',
                      'status': 'successful',
                      'description': 'Welcome bonus',
                    },
                  ],
                },
                'points/buy/wallet' => {'success': true},
                'wallets/get_user_wallet' => [
                  {
                    'wallet_type': 'deposit',
                    'currency': 'NGN',
                    'balance_cents': 50000,
                  },
                ],
                'price_negotiation/' ||
                'payments/deposit/history' ||
                'transactions/transactions/user/' => <Object?>[],
                _ => {'country': 'Nigeria', 'state': 'Lagos', 'city': 'Ikeja'},
              },
            ),
          );
        },
      ),
    );
    const newJob = (
      title: 'Office cleaning request',
      description: 'Clean a shared office every Friday.',
      categoryId: 'clean',
      minCents: 350000,
      maxCents: 500000,
    );
    var postAttempts = 0;
    const jobLocation = (country: 'Nigeria', state: 'Lagos', city: 'Ikeja');
    const jobCoverPath = 'jobs/uploaded-cover.png';
    final coverAsset = await rootBundle.load('assets/auth/dge-mark.png');
    final coverBytes = coverAsset.buffer.asUint8List(
      coverAsset.offsetInBytes,
      coverAsset.lengthInBytes,
    );
    final covers = [
      for (final name in ['cover.png', 'replacement.png', 'final-cover.png'])
        XFile.fromData(coverBytes, path: name, name: name),
    ].iterator;
    final uploadedImages = <ServiceImage>[];
    when(() => catalog.uploadJobImage('access', any<ServiceImage>()))
        .thenAnswer((invocation) async {
          uploadedImages.add(invocation.positionalArguments[1] as ServiceImage);
          return jobCoverPath;
        });
    when(
      () => catalog.postJob(
        'access',
        newJob,
        location: jobLocation,
        paymentMethod: 'cash',
        imagePath: jobCoverPath,
      ),
    ).thenAnswer((_) async {
      if (++postAttempts == 1) {
        throw const EcosystemFailure(
          'Review these fields and try again: Maximum budget.',
          kind: EcosystemFailureKind.validation,
        );
      }
    });
    const newService = (
      name: 'Weekly office cleaning',
      description: 'Scheduled office cleaning for teams and shared workplaces.',
      price: 2500.0,
      type: 'physical',
    );
    var serviceAttempts = 0;
    final saveService = Completer<void>();
    when(
      () => catalog.saveService(
        'access',
        newService,
        categoryId: 'clean',
        discountPercent: 10,
        keywords: 'office, cleaning',
      ),
    ).thenAnswer((_) async {
      if (++serviceAttempts == 1) {
        throw const EcosystemFailure(
          'This took longer than expected. '
          'Check your connection and try again.',
          kind: EcosystemFailureKind.timeout,
        );
      }
      await saveService.future;
    });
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
    var applications = 0;
    when(() => catalog.requestService('access', service)).thenAnswer((_) async {
      if (++applications == 1) {
        throw const EcosystemFailure(
          'Verify your identity in Profile & Settings before applying.',
          kind: EcosystemFailureKind.access,
        );
      }
    });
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
    var bidEligible = false;
    when(() => catalog.bidServices('access')).thenAnswer(
      (_) async => bidEligible
          ? const [
              (
                service: service,
                status: 'approved',
                type: 'physical',
                discount: false,
                discountPercent: 0,
              ),
            ]
          : const [],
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
    const JobQuery lagosJobs = (
      search: '',
      country: 'Nigeria',
      state: '',
      city: 'Lagos',
      categoryId: null,
      mine: false,
      nearMe: false,
    );
    when(() => catalog.jobs('access', lagosJobs))
        .thenAnswer((_) async => <PostedJob>[]);
    final JobSubmission delivered = (
      id: '6b5bff21-5f81-433e-a4ec-9b6bc9932dcf',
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
      payerName: 'Client',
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
          listingImagePickerProvider.overrideWithValue((_) async {
            covers.moveNext();
            return covers.current;
          }),
          workspaceApiProvider.overrideWithValue(
            WorkspaceApi(workspace, 'access'),
          ),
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
    final sheet = find.byType(SignInSuccessDrawer);
    expect(
      find.descendant(of: sheet, matching: find.text('SIGNED IN AS')),
      findsOneWidget,
    );
    final redirectLine = tester.getSize(
      find.descendant(
        of: sheet,
        matching: find.byType(LinearProgressIndicator),
      ),
    );
    expect(redirectLine.height, 1);
    expect(redirectLine.width, greaterThan(220));
    final enter = find.text('Enter DGE SPACE');
    final arrow = find.descendant(
      of: sheet,
      matching: find.byIcon(Icons.arrow_forward_rounded),
    );
    expect(tester.getCenter(arrow).dx, greaterThan(tester.getCenter(enter).dx));
    expect(find.widgetWithText(TextButton, 'Switch Account'), findsOneWidget);
    await tester.tap(enter);
    await tester.pumpAndSettle();
    final verificationTitle = find.text('Verify your email');
    final verificationDialog = find.ancestor(
      of: verificationTitle,
      matching: find.byType(Dialog),
    );
    expect(verificationDialog, findsOneWidget);
    final verificationContent = find.descendant(
      of: verificationDialog,
      matching: find.byType(SingleChildScrollView),
    );
    expect(tester.getCenter(verificationContent), const Offset(195, 422));
    final dialog = tester.element(verificationDialog);
    await tester.tap(find.text('Send verification link'));
    await tester.pumpAndSettle();
    expect(verificationEmails, 1);
    expect(verificationTitle, findsNothing);
    expect(tester.element(find.byType(Dialog)), same(dialog));
    expect(find.text('Verification email sent'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Discover Services'), findsOneWidget);
    final navigation = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(navigation.selectedIndex, 0);
    final walletTab = find.byKey(const ValueKey('raised-wallet-tab'));
    expect(tester.getSize(walletTab), const Size(52, 52));
    final walletIcon = find.descendant(
      of: walletTab,
      matching: find.byIcon(Icons.account_balance_wallet_outlined),
    );
    expect(tester.widget<Icon>(walletIcon).color, dgeGold);
    await tester.tap(walletTab);
    await tester.pumpAndSettle();
    expect(tester.widget<Icon>(walletIcon).color, Colors.white);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      2,
    );
    await tester.tap(find.widgetWithText(NavigationDestination, 'Ecosystem'));
    await tester.pumpAndSettle();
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
    expect(find.text('Service Details'), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    await tester.ensureVisible(find.text('Apply'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('Action unavailable').hitTestable(), findsOneWidget);
    expect(
      find.text('Verify your identity in Profile & Settings before applying.'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Apply'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('Request sent to Sam.'), findsOneWidget);
    verify(() => catalog.requestService('access', service)).called(2);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('My Jobs'));
    await tester.pumpAndSettle();
    expect(find.text('Create New Service'), findsOneWidget);
    expect(find.text('Search this page'), findsNothing);
    final analytics = find.widgetWithText(Card, 'Listed');
    final analyticsSurface = tester.widget<Material>(
      find.descendant(of: analytics, matching: find.byType(Material)).first,
    );
    expect(analyticsSurface.color, Colors.white);
    expect(analyticsSurface.elevation, greaterThan(0));
    expect(analyticsSurface.shadowColor, dgeGold.withValues(alpha: .45));
    final allStatus = find.widgetWithText(ChoiceChip, 'All');
    final rejected = find.widgetWithText(ChoiceChip, 'Rejected');
    expect(tester.getCenter(allStatus).dy, tester.getCenter(rejected).dy);
    await tester.tap(find.text('Create New Service'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Enter service name'),
      newService.name,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Enter description'),
      newService.description,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Enter price'),
      '2500',
    );
    final discount = find.text('Yes');
    await tester.ensureVisible(discount);
    await tester.tap(discount);
    await tester.pumpAndSettle();
    final percent = find.widgetWithText(TextField, 'Enter percentage');
    await tester.ensureVisible(percent);
    await tester.enterText(percent, '10');
    final serviceType = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(serviceType);
    await tester.tap(serviceType);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Physical').last);
    await tester.pumpAndSettle();
    final category = find.widgetWithText(ChoiceChip, 'Cleaning');
    await tester.ensureVisible(category);
    await tester.tap(category);
    await tester.enterText(
      find.widgetWithText(TextField, 'e.g. design, logo, branding'),
      'office, cleaning',
    );
    final create = find.text('Create Service');
    await tester.ensureVisible(create);
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(find.text('Request timed out').hitTestable(), findsOneWidget);
    expect(find.text(newService.name), findsOneWidget);
    await tester.ensureVisible(create);
    await tester.pumpAndSettle();
    await tester.tap(create);
    await tester.pump();
    expect(find.bySemanticsLabel('Loading Create Service'), findsOneWidget);
    saveService.complete();
    await tester.pumpAndSettle();
    expect(find.text('Service submitted for review.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(NavigationDestination, 'Posted'));
    await tester.pumpAndSettle();
    expect(find.text('Job Board'), findsOneWidget);
    expect(find.text('Office cleaning job').hitTestable(), findsOneWidget);
    expect(find.byIcon(Icons.image_outlined), findsNothing);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('City / Area'), findsNothing);
    final filters = find.text('Filters');
    for (final label in ['Jobs Near Me', 'All locations']) {
      expect(
        tester.getCenter(find.text(label)).dy,
        tester.getCenter(filters).dy,
      );
    }
    await tester.tap(filters);
    await tester.pumpAndSettle();
    expect(find.text('Job Filters'), findsOneWidget);
    expect(find.text('City / Area'), findsOneWidget);
    await tester.tap(find.text('Lagos'));
    await tester.pumpAndSettle();
    expect(find.text('Job Filters'), findsOneWidget);
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    expect(find.text('Nigeria › Lagos'), findsOneWidget);
    verify(() => catalog.jobs('access', lagosJobs)).called(1);
    await tester.tap(filters);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(find.text('All locations'), findsOneWidget);
    expect(find.text('Office cleaning job'), findsOneWidget);
    await tester.tap(find.text('Post Job'));
    tester.view.physicalSize = const Size(320, 540);
    await tester.pumpAndSettle();
    expect(find.text('Post a Job').hitTestable(), findsOneWidget);
    final drawer = find.byType(PostJobDrawer);
    Finder jobField(String label) =>
        find.descendant(of: drawer, matching: _inputWithLabel(label));
    await tester.enterText(jobField('Job Title *'), newJob.title);
    await tester.enterText(jobField('Description *'), newJob.description);
    tester.view.viewInsets = const FakeViewPadding(bottom: 245);
    await tester.pumpAndSettle();
    expect(find.text('Post a Job').hitTestable(), findsOneWidget);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    final jobCategory = find.descendant(
      of: drawer,
      matching: find.widgetWithText(ChoiceChip, 'Cleaning'),
    );
    await tester.ensureVisible(jobCategory);
    await tester.tap(jobCategory);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(jobField('City / Town / Locality'))
          .controller
          ?.text,
      'Ikeja',
    );
    await tester.ensureVisible(jobField('Min'));
    await tester.enterText(jobField('Min'), '3500');
    await tester.enterText(jobField('Max'), '5000');
    final method = find.widgetWithText(
      DropdownButtonFormField<String>,
      'Payment Method *',
    );
    await tester.ensureVisible(method);
    await tester.tap(method);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Offline (Cash) Payment').last);
    await tester.pumpAndSettle();
    final publish = find.descendant(
      of: drawer,
      matching: find.text('Post Job'),
    );
    await tester.ensureVisible(publish);
    final chooseCover = find.text('Choose cover image');
    expect(chooseCover.hitTestable(), findsOneWidget);
    await tester.tap(chooseCover);
    await tester.pumpAndSettle();
    final coverPreview = find.byWidgetPredicate(
      (widget) =>
          widget is Image && widget.semanticLabel == 'Selected job cover image',
    );
    await tester.ensureVisible(coverPreview);
    expect(coverPreview.hitTestable(), findsOneWidget);
    expect(find.text('cover.png'), findsOneWidget);
    final replaceCover = find.text('Replace image');
    await tester.ensureVisible(replaceCover);
    await tester.tap(replaceCover);
    await tester.pumpAndSettle();
    expect(find.text('cover.png'), findsNothing);
    expect(find.text('replacement.png'), findsOneWidget);

    final removeCover = find.text('Remove image');
    await tester.ensureVisible(removeCover);
    await tester.tap(removeCover);
    await tester.pumpAndSettle();
    expect(coverPreview, findsNothing);
    await tester.ensureVisible(chooseCover);
    await tester.tap(chooseCover);
    await tester.pumpAndSettle();
    expect(find.text('final-cover.png'), findsOneWidget);
    expect(uploadedImages, isEmpty);

    await tester.ensureVisible(publish);
    await tester.tap(publish);
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.text('Check your details').hitTestable(), findsOneWidget);
    expect(find.text(newJob.title), findsOneWidget);
    await tester.ensureVisible(publish);
    await tester.pumpAndSettle();
    await tester.tap(publish);
    await tester.pumpAndSettle();
    expect(find.text('Job posted.'), findsOneWidget);
    verify(
      () => catalog.postJob(
        'access',
        newJob,
        location: jobLocation,
        paymentMethod: 'cash',
        imagePath: jobCoverPath,
      ),
    ).called(2);
    expect(uploadedImages.map((image) => image.filename), ['final-cover.png']);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(RefreshIndicator), const Offset(0, -500));
    await tester.pumpAndSettle();
    final viewJob = find.text('View Job');
    await tester.ensureVisible(viewJob);
    await tester.tap(viewJob);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Apply for This Job'));
    await tester.tap(find.text('Apply for This Job'));
    await tester.pumpAndSettle();

    expect(find.text('Service Profile Required'), findsOneWidget);
    expect(find.text('Create Service Profile'), findsOneWidget);
    final priceField = _inputWithLabel('Your bid price');
    final coverField = _inputWithLabel('Cover message (optional)');
    expect(tester.widget<TextField>(priceField).enabled, isFalse);
    expect(tester.widget<TextField>(coverField).enabled, isFalse);
    final preset = find.widgetWithText(ChoiceChip, '₦1,525');
    expect(tester.widget<ChoiceChip>(preset).onSelected, isNull);
    final bidButton = find.widgetWithText(FilledButton, 'Submit Bid');
    expect(tester.widget<FilledButton>(bidButton).onPressed, isNull);
    await tester.tap(find.byTooltip('Close').last);
    await tester.pumpAndSettle();

    bidEligible = true;
    await tester.tap(find.text('Apply for This Job'));
    await tester.pumpAndSettle();
    expect(find.text('Service Profile Required'), findsNothing);
    await tester.ensureVisible(preset);
    await tester.tap(preset);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(preset).selected, isTrue);
    expect(tester.widget<TextField>(priceField).controller?.text, '1525');

    await tester.tap(find.text('Select your approved service'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home cleaning').last);
    await tester.pumpAndSettle();
    await tester.enterText(priceField, '1750.50');
    await tester.enterText(coverField, 'Available Monday.');
    await tester.pump();
    expect(find.text('17 / 300'), findsOneWidget);
    tester.view.physicalSize = const Size(320, 540);
    tester.view.viewInsets = const FakeViewPadding(bottom: 245);
    await tester.pumpAndSettle();
    expect(find.text('Submit Bid').hitTestable(), findsOneWidget);
    tester.view.resetViewInsets();
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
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
    expect(find.text('Held in Escrow'), findsOneWidget);
    expect(find.widgetWithText(CircleAvatar, 'S'), findsOneWidget);
    expect(tester.widget<Text>(find.text('Work delivered')).maxLines, 2);
    await tester.tap(find.text('View Submission'));
    await tester.pumpAndSettle();
    expect(find.text('Submission Details'), findsOneWidget);
    final releaseAction = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Approve & Release Funds'),
    );
    expect(releaseAction.style?.backgroundColor?.resolve({}), dgeGold);
    expect(find.text('No attachments included'), findsOneWidget);
    expect(find.byIcon(Icons.inventory_2_outlined), findsNothing);
    expect(find.text('6b5bff21…932dcf'), findsOneWidget);
    final messenger = tester.binding.defaultBinaryMessenger;
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final copyId = find.byTooltip('Copy submission ID');
    await tester.ensureVisible(copyId);
    await tester.tap(copyId);
    await tester.pumpAndSettle();
    expect(copied, delivered.id);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ongoing Jobs'));
    await tester.tap(find.text('Ongoing Jobs'));
    await tester.pumpAndSettle();
    final ongoingCard = find.widgetWithText(Card, 'Workstream & Details');
    expect(
      tester
          .widget<Material>(
            find
                .descendant(of: ongoingCard, matching: find.byType(Material))
                .first,
          )
          .color,
      Colors.white,
    );
    await tester.tap(find.text('Workstream & Details'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(320, 540);
    await tester.pumpAndSettle();
    expect(
      find.text('Approve & Release Payment').hitTestable(),
      findsOneWidget,
    );
    final refund = find.text('Request Refund').hitTestable();
    final dispute = find.text('Dispute Contract').hitTestable();
    expect(tester.getCenter(refund).dy, tester.getCenter(dispute).dy);
    for (final (label, fill) in [
      ('Request Refund', const Color(0xFFF3F1EC)),
      ('Dispute Contract', const Color(0xFFFEF2F2)),
    ]) {
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, label).hitTestable(),
      );
      expect(button.style?.backgroundColor?.resolve({}), fill);
      expect(button.style?.side, isNull);
    }
    final original = find.text('View Original Service');
    final originalLink = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'View Original Service'),
    );
    expect(originalLink.style?.foregroundColor?.resolve({}), dgeGold);
    await tester.ensureVisible(original);
    await tester.tap(original);
    await tester.pumpAndSettle();
    expect(find.text('Original Service').hitTestable(), findsOneWidget);
    expect(find.text('Service Listing'), findsOneWidget);
    expect(find.text('Platform Escrow'), findsOneWidget);
    final done = find.text('Done');
    await tester.ensureVisible(done);
    await tester.pumpAndSettle();
    await tester.tap(done.hitTestable());
    await tester.pumpAndSettle();
    final deliverable = find.widgetWithText(ListTile, 'Work delivered');
    await tester.ensureVisible(deliverable);
    await tester.pumpAndSettle();
    await tester.tap(deliverable.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Submission Details'), findsOneWidget);
    final issue = find.text('Report an Issue');
    final approve = find.text('Approve & Release Funds');
    expect(issue.hitTestable(), findsOneWidget);
    expect(approve.hitTestable(), findsOneWidget);
    await tester.tap(issue);
    await tester.pumpAndSettle();
    expect(find.text('Open a dispute for this escrow?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    verifyNever(
      () => catalog.actOnContract('access', 'contract', EscrowAction.dispute),
    );
    await tester.tap(approve);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('AMOUNT TO RELEASE'), findsOneWidget);
    expect(
      find.textContaining('No extra funds leave your wallet'),
      findsOneWidget,
    );
    expect(find.textContaining('after fees, if any'), findsNothing);
    expect(
      tester.widget<Text>(find.text('Escrow Wallet')).style?.fontWeight,
      FontWeight.w600,
    );
    final release = find.text('Release NGN 120.00');
    await tester.scrollUntilVisible(
      release,
      100,
      scrollable: find.ancestor(
        of: find.text('AMOUNT TO RELEASE'),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(release.hitTestable());
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    verify(
      () => catalog.actOnContract('access', 'contract', EscrowAction.release),
    ).called(1);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();

    final account = find.byType(AccountPage);
    expect(account, findsOneWidget);
    final accountScaffold = tester.widget<Scaffold>(
      find.descendant(of: account, matching: find.byType(Scaffold)),
    );
    expect(accountScaffold.backgroundColor, const Color(0xFFF8F7F4));
    expect(find.text('samdav'), findsOneWidget);
    expect(find.text('sam@example.com'), findsOneWidget);
    expect(find.text('1 Active'), findsOneWidget);
    final pointsEntry = find.text('DGE Points');
    expect(pointsEntry.hitTestable(), findsOneWidget);
    expect(
      tester.getCenter(pointsEntry).dy,
      greaterThan(tester.getCenter(find.text('Escrow')).dy),
    );
    expect(
      tester.getCenter(pointsEntry).dy,
      lessThan(tester.getCenter(find.text('Negotiations')).dy),
    );
    await tester.tap(pointsEntry);
    await tester.pumpAndSettle();
    expect(find.text('TOTAL DGE POINTS'), findsOneWidget);
    await tester.tap(find.byTooltip('Fair-use policy'));
    await tester.pumpAndSettle();
    expect(find.text('DGE Points Fair-Use Policy'), findsOneWidget);
    expect(find.text('Driving & Logistics'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+10'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm Purchase'), findsOneWidget);
    expect(pointsPurchase, isNull);
    await tester.tap(find.text('Buy with Wallet'));
    await tester.pumpAndSettle();
    expect(pointsPurchase?.data, {'points': 10});
    expect(find.text('Completed Ride Trip #5b0a'), findsOneWidget);
    expect(find.text('−2 PTS'), findsOneWidget);
    expect(find.text('+10 PTS'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));

    await tester.tap(find.text('Escrow'));
    await tester.pumpAndSettle();
    expect(find.text('TOTAL HELD IN ESCROW'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Negotiations'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('raised-wallet-tab')), findsOneWidget);
    expect(find.text('No Outgoing Negotiations'), findsOneWidget);
    await tester.tap(find.text('Browse Open Jobs'));
    await tester.pumpAndSettle();
    expect(find.text('Job Board'), findsOneWidget);
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();

    final signOut = find.widgetWithText(FilledButton, 'Sign out');
    final signOutStyle = tester.widget<FilledButton>(signOut).style;
    expect(signOutStyle?.backgroundColor?.resolve({}), const Color(0xFFFEF2F2));
    await tester.ensureVisible(signOut);
    await tester.tap(signOut);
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

  testWidgets(
    'signature input keeps its label and decorates focus and errors',
    (tester) async {
      final form = GlobalKey<FormState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Form(
              key: form,
              child: Column(
                children: [
                  DgeInput(
                    label: 'Bid amount',
                    currency: true,
                    validator: (value) => value == '100' ? null : 'Enter 100.',
                  ),
                  const SizedBox(height: 20),
                  const DgeInput(
                    label: 'Cover note',
                    maxLines: 3,
                    maxLength: 300,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      Finder surface(String label) => find.descendant(
        of: find.widgetWithText(DgeInput, label),
        matching: find.byType(AnimatedContainer),
      );
      BoxDecoration decoration(String label) =>
          tester.widget<AnimatedContainer>(surface(label)).decoration!
              as BoxDecoration;
      final amount = surface('Bid amount');
      expect(tester.getSize(amount).height, 52);
      expect(decoration('Bid amount').color, const Color(0xFFF8F7F4));
      expect(decoration('Bid amount').borderRadius, BorderRadius.circular(14));
      expect(
        decoration('Bid amount').border,
        Border.all(color: const Color(0xFFE8E4DC)),
      );
      await tester.tap(_inputWithLabel('Bid amount'));
      await tester.pumpAndSettle();
      expect(find.text('Bid amount'), findsOneWidget);
      expect(find.text('₦'), findsOneWidget);
      expect(decoration('Bid amount').color, Colors.white);
      expect(
        decoration('Bid amount').border,
        Border.all(color: const Color(0xFFB88A1E), width: 1.5),
      );
      expect(decoration('Bid amount').boxShadow?.single.spreadRadius, 4);
      expect(form.currentState!.validate(), isFalse);
      await tester.pumpAndSettle();
      expect(decoration('Bid amount').color, const Color(0xFFFEF2F2));
      expect(find.text('Enter 100.'), findsOneWidget);
      await tester.enterText(_inputWithLabel('Bid amount'), '100');
      expect(form.currentState!.validate(), isTrue);
      await tester.enterText(_inputWithLabel('Cover note'), 'Ready');
      await tester.pumpAndSettle();
      expect(
        tester
            .getRect(surface('Cover note'))
            .contains(tester.getCenter(find.text('5 / 300'))),
        isTrue,
      );
    },
  );
}

Finder _inputWithLabel(String label) => find.descendant(
  of: find.widgetWithText(DgeInput, label),
  matching: find.byType(TextField),
);
