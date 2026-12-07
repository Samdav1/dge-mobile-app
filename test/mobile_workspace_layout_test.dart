import 'package:dge_app/app/theme/app_theme.dart';
import 'package:dge_app/core/widgets/dge_app_bar.dart';
import 'package:dge_app/features/ecosystem/domain/ecosystem_repository.dart';
import 'package:dge_app/features/ecosystem/presentation/ecosystem_page.dart';
import 'package:dge_app/features/ecosystem/presentation/ecosystem_providers.dart';
import 'package:dge_app/features/ecosystem/presentation/job_contract_drawers.dart';
import 'package:dge_app/features/ecosystem/presentation/marketplace_pages.dart';
import 'package:dge_app/features/ecosystem/presentation/service_category_icon.dart';
import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dge_app/features/workspace/presentation/negotiations_page.dart';
import 'package:dge_app/features/workspace/presentation/ride_booking.dart';
import 'package:dge_app/features/workspace/presentation/ride_map.dart';
import 'package:dge_app/features/workspace/presentation/workspace_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() async {
    final inter = FontLoader('Inter');
    for (final face in [
      'Regular',
      'Medium',
      'SemiBold',
      'Bold',
      'ExtraBold',
      'Italic',
    ]) {
      inter.addFont(rootBundle.load('assets/fonts/inter/Inter-$face.ttf'));
    }
    await inter.load();
  });

  test('distinguishes modeling from printing when both have generic icons', () {
    expect(inferServiceIcon('3D Modeler'), Icons.view_in_ar_outlined);
    expect(inferServiceIcon('3D Printing Service'), Icons.print_outlined);
  });

  testWidgets(
    'the create service drawer scrolls and searches on a short phone',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 510));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            categoriesProvider.overrideWith(
              (_) async => [
                for (var i = 0; i < 10; i++)
                  ServiceCategory(id: 'category-$i', name: 'Category $i'),
                const ServiceCategory(id: 'web', name: 'Web Developer'),
              ],
            ),
          ],
          child: _app(
            ThemeMode.dark,
            Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      openServiceEditor(context, categoryId: 'category-0'),
                  child: const Text('List Your Service'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('List Your Service'));
      await tester.pumpAndSettle();
      final handle = find.bySemanticsLabel('Create service drawer handle');
      expect(handle.hitTestable(), findsOneWidget);
      final grip = tester.widget<DecoratedBox>(
        find.descendant(of: handle, matching: find.byType(DecoratedBox)).first,
      );
      expect((grip.decoration as ShapeDecoration).color, dgeGold);
      expect(find.text('Create Services').hitTestable(), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('0/100 (min 10)')).style?.color,
        dgeGold,
      );
      expect(
        tester.widget<BottomSheet>(find.byType(BottomSheet)).backgroundColor,
        Colors.white,
      );
      final category = find.widgetWithText(ChoiceChip, 'Category 0');
      expect(tester.widget<ChoiceChip>(category).selected, isTrue);

      final search = find.text('Search 1 more category…');
      await tester.ensureVisible(search);
      await tester.tap(search);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).hitTestable(), 'web dev');
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Web Developer').hitTestable());
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(
              find.widgetWithText(ChoiceChip, 'Web Developer'),
            )
            .selected,
        isTrue,
      );

      final submit = find.text('Create Service');
      await tester.ensureVisible(submit);
      expect(submit.hitTestable(), findsOneWidget);
      expect(find.text('Upload image').hitTestable(), findsOneWidget);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(
        find.text('Enter at least 10 characters.').hitTestable(),
        findsOneWidget,
      );
      await tester.drag(handle, const Offset(0, 80));
      await tester.pumpAndSettle();
      expect(find.text('Create Services'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Accepted Requests opens the matching escrow or offer', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 650));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/'));
    addTearDown(dio.close);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          handler.resolve(
            Response<Object?>(
              requestOptions: request,
              data: switch (request.path) {
                'users/me' => {'id': 'buyer'},
                'escrow/escrows/' => [
                  {'id': 'escrow-1', 'payment_negotiation_id': 'linked'},
                ],
                _ => [
                  {
                    'id': 'linked',
                    'initiator_id': 'seller',
                    'receiver_id': 'buyer',
                    'initiator': {'username': 'Rehack'},
                    'services': {
                      'name': 'Web Development',
                      'user_id': 'seller',
                    },
                    'status': 'accepted',
                    'proposed_price_cents': 500000,
                    'updated_at': '2026-11-12T08:34:00',
                  },
                  {
                    'id': 'cash',
                    'status': 'accepted',
                    'payment_method': 'cash',
                    'services': {'name': 'Design Consultation'},
                  },
                  {
                    'id': 'pending',
                    'status': 'pending',
                    'services': {'name': 'Pending offer'},
                  },
                ],
              },
            ),
          );
        },
      ),
    );
    String? openedEscrow;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceApiProvider.overrideWithValue(WorkspaceApi(dio, 'token')),
          jobContractProvider.overrideWith((_, id) async {
            openedEscrow = id;
            return (
              id: id,
              title: 'Web Development',
              status: 'held',
              amountCents: 500000,
              currency: 'NGN',
              paymentMethod: 'platform',
              payerId: 'buyer',
              payeeId: 'seller',
              provider: 'Rehack',
              providerEmail: null,
              description: null,
              createdAt: DateTime.utc(2026),
              submissions: const <JobSubmission>[],
            );
          }),
          currentUserIdProvider.overrideWith((_) async => 'buyer'),
        ],
        child: _app(ThemeMode.dark, const NegotiationsPage(acceptedOnly: true)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Accepted Requests'), findsOneWidget);
    expect(find.text('Pending offer'), findsNothing);
    expect(find.text('NGN 5,000.00'), findsOneWidget);
    final avatar = tester.widget<CircleAvatar>(
      find.widgetWithText(CircleAvatar, 'R'),
    );
    expect(avatar.backgroundColor, dgeGold);
    expect(
      tester.widget<Text>(find.text('View Job Details')).style?.color,
      dgeGold,
    );
    expect(find.text('Nov 12, 8:34 AM'), findsOneWidget);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      const Color(0xFFF8F7F4),
    );
    expect(
      tester.widget<AppBar>(find.byType(AppBar)).backgroundColor,
      Colors.white,
    );
    await tester.tap(find.text('View Job Details'));
    await tester.pumpAndSettle();
    expect(openedEscrow, 'escrow-1');
    expect(find.text('Job Details'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View Request Details'));
    await tester.pumpAndSettle();
    expect(find.text('Accepted Offer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets(
      'Ecosystem renders backend icons at phone and tablet widths in $mode',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              categoriesProvider.overrideWith(
                (_) async => const [
                  ServiceCategory(
                    id: 'chef',
                    name: 'Personal Chef',
                    description: 'Private chefs and bespoke dining',
                    icon: '🍳',
                    count: 18,
                  ),
                  ServiceCategory(
                    id: 'moving',
                    name: 'Move Turnover',
                    icon: 'Briefcase',
                    count: 28,
                  ),
                  ServiceCategory(
                    id: 'engineering',
                    name: 'Acoustical and Architectural Engineering',
                    count: 4,
                  ),
                ],
              ),
              servicesProvider.overrideWith(
                (_, query) async => query.categoryId == 'moving'
                    ? []
                    : const [
                        CatalogService(
                          id: 'service',
                          providerId: 'provider',
                          provider: 'Chef Sam',
                          name: 'Private Chef Banquet',
                          description: 'Private dining',
                          price: 180,
                          upvotes: 8,
                          categoryIds: ['chef'],
                          reviews: [ServiceReview(5, 'On time')],
                        ),
                      ],
              ),
            ],
            child: _app(mode, const EcosystemPage()),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.text('Discover Services')))
              .textTheme
              .headlineSmall
              ?.fontFamily,
          'Inter',
        );
        final allChip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, 'All'),
        );
        expect(allChip.selectedColor, dgeGold);
        expect(allChip.labelStyle?.color, Colors.white);
        expect(
          tester.widget<Text>(find.text('Service Categories')).maxLines,
          1,
        );
        expect(find.text('🍳'), findsWidgets);
        expect(find.byIcon(Icons.local_shipping_outlined), findsWidgets);
        expect(find.text('18 available'), findsOneWidget);
        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpAndSettle();
        final shortCard = find.widgetWithText(Card, '18 available');
        final longCard = find.widgetWithText(Card, '4 available');
        expect(tester.getSize(shortCard), tester.getSize(longCard));
        expect(
          tester.widget<Text>(find.text('Category Spotlights')).maxLines,
          1,
        );
        final spotlight = find.widgetWithText(
          ListTile,
          'Private chefs and bespoke dining',
        );
        final spotlightText = tester.widget<Text>(
          find.descendant(
            of: spotlight,
            matching: find.text('Private chefs and bespoke dining'),
          ),
        );
        expect(spotlightText.maxLines, 1);
        expect(spotlightText.overflow, TextOverflow.ellipsis);
        final moving = find.text('28 available');
        await tester.ensureVisible(moving);
        await tester.pumpAndSettle();
        await tester.tap(moving);
        await tester.pumpAndSettle();
        expect(
          find.text('No approved services are listed in Move Turnover yet.'),
          findsOneWidget,
        );
        expect(find.text('List Your Service').hitTestable(), findsOneWidget);
        expect(find.text('All Types'), findsOneWidget);
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          0,
        );
        await tester.tap(find.text('Back to Ecosystem'));
        await tester.pumpAndSettle();
        expect(find.text('Service Categories'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.binding.setSurfaceSize(const Size(768, 1024));
        await tester.pumpAndSettle();
        expect(tester.getSize(shortCard), tester.getSize(longCard));
        expect(find.text('Verified Highlights'), findsOneWidget);
        final requestStyle = tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Request service'),
            )
            .style!;
        expect(requestStyle.backgroundColor!.resolve({}), dgeGold);
        expect(requestStyle.foregroundColor!.resolve({}), Colors.white);
        expect(
          requestStyle.backgroundColor!.resolve({WidgetState.hovered}),
          Colors.white,
        );
        expect(
          requestStyle.foregroundColor!.resolve({WidgetState.hovered}),
          dgeGold,
        );
        await tester.enterText(find.byType(EditableText), 'moving');
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(find.text('Matching categories'), findsOneWidget);
        expect(find.text('18 available'), findsNothing);
        await tester.ensureVisible(moving);
        await tester.tap(moving);
        await tester.pumpAndSettle();
        expect(
          find.text('No approved services are listed in Move Turnover yet.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('escrow states and contract drawer fit at 390 px in $mode', (
      tester,
    ) async {
      await _phone(tester);
      final JobContract held = (
        id: 'escrow-1',
        title: 'Commercial office renovation and interior design',
        description: 'Office renovation',
        status: 'held',
        amountCents: 125000000,
        currency: 'NGN',
        paymentMethod: 'platform',
        payerId: 'client',
        payeeId: 'provider',
        provider: 'Provider',
        providerEmail: null,
        createdAt: DateTime.utc(2026),
        submissions: [
          (
            id: 'submission-abcdef-123456',
            text: 'Attached deliverables',
            createdAt: DateTime.utc(2026),
            images: [Uri.https('files.example', 'preview.png')],
            attachments: [Uri.https('files.example', 'deliverables.zip')],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            jobContractsProvider.overrideWith((ref) async => [held]),
            jobContractProvider.overrideWith((ref, id) async => held),
            currentUserIdProvider.overrideWith((ref) async => 'client'),
          ],
          child: _app(
            mode,
            const Scaffold(body: JobContractsList(escrowHub: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Held'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View Contract'));
      await tester.pumpAndSettle();
      expect(find.text('Escrow Contract Details'), findsOneWidget);
      expect(
        tester.widget<BottomSheet>(find.byType(BottomSheet)).backgroundColor,
        Colors.white,
      );
      final drawerTitle = tester.element(find.text('Escrow Contract Details'));
      expect(Theme.of(drawerTitle).brightness, Brightness.light);
      expect(Theme.of(drawerTitle).colorScheme.onPrimary, Colors.white);
      final sheet = find.byType(BottomSheet);
      final sheetTheme = Theme.of(tester.element(sheet)).bottomSheetTheme;
      expect(sheetTheme.dragHandleColor, dgeGold);
      expect(sheetTheme.shadowColor, dgeGold.withValues(alpha: .55));
      expect(tester.widget<BottomSheet>(sheet).elevation, greaterThan(0));
      expect(find.text('JOB TIMELINE'), findsOneWidget);
      expect(find.text('Held · Awaiting your approval'), findsOneWidget);
      expect(find.text('Payment Released'), findsOneWidget);
      final timelineSurface = tester
          .element(find.text('Escrow created'))
          .findAncestorWidgetOfExactType<Material>()!;
      expect(timelineSurface.color, Colors.white);
      expect(timelineSurface.elevation, 0);
      final work = find.widgetWithText(ListTile, 'Attached deliverables');
      await tester.ensureVisible(work);
      await tester.pumpAndSettle();
      await tester.tap(work.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Submission Details'), findsOneWidget);
      expect(find.text('No attachments included'), findsNothing);
      expect(find.widgetWithText(ListTile, 'deliverables.zip'), findsOneWidget);
      final preview = find.widgetWithText(ListTile, 'preview.png');
      await tester.ensureVisible(preview);
      await tester.tap(preview);
      await tester.pumpAndSettle();
      expect(find.text('Deliverable Preview'), findsOneWidget);
      await tester.tap(find.byTooltip('Close').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      final disputed = find.widgetWithText(ChoiceChip, 'Disputed');
      await tester.ensureVisible(disputed);
      await tester.tap(disputed);
      await tester.pumpAndSettle();
      expect(find.text('No disputed contracts'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('accepted offer drawer fits at 390 px in $mode', (
      tester,
    ) async {
      await _phone(tester);
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/'));
      addTearDown(dio.close);
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) => handler.resolve(
            Response<Object?>(
              requestOptions: request,
              data: request.path == 'users/me'
                  ? {'id': 'buyer'}
                  : [
                      {
                        'id': 'offer',
                        'initiator_id': 'seller',
                        'receiver_id': 'buyer',
                        'status': 'accepted',
                        'services': {'name': 'Commercial office renovation'},
                        'proposed_price_cents': 125000000,
                        'payment_method': 'platform',
                      },
                    ],
            ),
          ),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workspaceApiProvider.overrideWithValue(WorkspaceApi(dio, 'token')),
          ],
          child: _app(mode, const NegotiationsPage()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Incoming Offers'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(find.text('Accepted Offer'), findsOneWidget);
      expect(find.text('Agreed price'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ride booking sheet fits at 390 px in $mode', (tester) async {
      await _phone(tester);
      await tester.pumpWidget(
        ProviderScope(child: _app(mode, const Scaffold(body: RideBooking()))),
      );
      if (RideMap.configured) {
        final map = find.byType(RideMap);
        final center = tester.getCenter(map);
        await tester.tapAt(center - const Offset(25, 20));
        await tester.pumpAndSettle();
        await tester.tapAt(center + const Offset(25, 20));
        await tester.pumpAndSettle();
        expect(tester.widget<RideMap>(map).pickup, isNotNull);
        expect(tester.widget<RideMap>(map).destination, isNotNull);
      }
      await tester.ensureVisible(find.text('Find Drivers'));
      expect(find.text('Find Drivers').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

Future<void> _phone(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

Widget _app(ThemeMode mode, Widget home) => MaterialApp(
  theme: AppTheme.light,
  darkTheme: AppTheme.dark,
  themeMode: mode,
  home: home,
);
