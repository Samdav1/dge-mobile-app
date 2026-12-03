import 'package:dge_app/app/theme/app_theme.dart';
import 'package:dge_app/core/widgets/dge_app_bar.dart';
import 'package:dge_app/features/ecosystem/domain/ecosystem_repository.dart';
import 'package:dge_app/features/ecosystem/presentation/ecosystem_page.dart';
import 'package:dge_app/features/ecosystem/presentation/ecosystem_providers.dart';
import 'package:dge_app/features/ecosystem/presentation/job_contract_drawers.dart';
import 'package:dge_app/features/ecosystem/presentation/service_category_icon.dart';
import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dge_app/features/workspace/presentation/negotiations_page.dart';
import 'package:dge_app/features/workspace/presentation/ride_booking.dart';
import 'package:dge_app/features/workspace/presentation/ride_map.dart';
import 'package:dge_app/features/workspace/presentation/workspace_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('distinguishes modeling from printing when both have generic icons', () {
    expect(inferServiceIcon('3D Modeler'), Icons.view_in_ar_outlined);
    expect(inferServiceIcon('3D Printing Service'), Icons.print_outlined);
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
                    icon: '🍳',
                    count: 18,
                  ),
                  ServiceCategory(
                    id: 'moving',
                    name: 'Move Turnover',
                    icon: 'Briefcase',
                    count: 28,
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
        expect(find.text('Verified Highlights'), findsOneWidget);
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
        submissions: [],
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
