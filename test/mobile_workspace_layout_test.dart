import 'package:dge_app/app/theme/app_theme.dart';
import 'package:dge_app/core/widgets/dge_app_bar.dart';
import 'package:dge_app/features/ecosystem/domain/ecosystem_repository.dart';
import 'package:dge_app/features/ecosystem/presentation/ecosystem_page.dart';
import 'package:dge_app/features/ecosystem/presentation/ecosystem_providers.dart';
import 'package:dge_app/features/ecosystem/presentation/job_contract_drawers.dart';
import 'package:dge_app/features/ecosystem/presentation/listing_image_field.dart';
import 'package:dge_app/features/ecosystem/presentation/marketplace_pages.dart';
import 'package:dge_app/features/ecosystem/presentation/service_category_icon.dart';
import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dge_app/features/workspace/presentation/negotiations_page.dart';
import 'package:dge_app/features/workspace/presentation/ride_booking.dart';
import 'package:dge_app/features/workspace/presentation/workspace_ui.dart';
import 'package:dio/dio.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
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
      final logo = await rootBundle.load('assets/auth/dge-mark.png');
      final bytes = logo.buffer.asUint8List(
        logo.offsetInBytes,
        logo.lengthInBytes,
      );
      final photos = [
        XFile.fromData(
          bytes,
          path: 'service-photo.png',
          name: 'service-photo.png',
        ),
        null,
        XFile.fromData(bytes, path: 'replacement.png', name: 'replacement.png'),
      ].iterator;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            listingImagePickerProvider.overrideWithValue((_) async {
              photos.moveNext();
              return photos.current;
            }),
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
      expect(find.text('At least 10 characters'), findsOneWidget);
      expect(find.text('0 / 1000'), findsOneWidget);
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
      final upload = find.text('Upload image');
      expect(upload.hitTestable(), findsOneWidget);
      await tester.tap(upload);
      await tester.pumpAndSettle();
      final preview = find.byWidgetPredicate(
        (widget) =>
            widget is Image && widget.semanticLabel == 'Selected service image',
      );
      expect(preview, findsOneWidget);
      expect(tester.getSize(preview).width, 280);
      expect(find.text('service-photo.png'), findsOneWidget);
      await tester.runAsync(
        () => precacheImage(
          tester.widget<Image>(preview).image,
          tester.element(preview),
        ),
      );
      await tester.pump();
      final rendered = find.descendant(
        of: preview,
        matching: find.byType(RawImage),
      );
      expect(tester.widget<RawImage>(rendered).image, isNotNull);

      final replace = find.text('Replace image');
      await tester.ensureVisible(replace);
      await tester.tap(replace);
      await tester.pumpAndSettle();
      expect(find.text('service-photo.png'), findsOneWidget);
      await tester.tap(replace);
      await tester.pumpAndSettle();
      expect(find.text('service-photo.png'), findsNothing);
      expect(find.text('replacement.png'), findsOneWidget);
      expect(preview, findsOneWidget);

      final remove = find.text('Remove image');
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(preview, findsNothing);
      expect(upload, findsOneWidget);
      await tester.ensureVisible(submit);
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
              payerName: 'Client',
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
      final providerView = mode == ThemeMode.dark;
      final JobContract held = (
        id: '46f63b1a-497b-40b7-b706-27a556af356b',
        title: 'Commercial office renovation and interior design',
        description: 'Office renovation',
        status: 'held',
        amountCents: 125000000,
        currency: 'NGN',
        paymentMethod: 'platform',
        payerId: 'client',
        payerName: 'Client',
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
      final workspace = Dio(BaseOptions(baseUrl: 'https://example.test/'));
      addTearDown(workspace.close);
      WorkspaceRow? requestedChat;
      workspace.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path == 'conversations/create_conversations') {
              requestedChat = options.data as WorkspaceRow;
            }
            final response = switch (options.path) {
              'users/me' => {'id': 'client'},
              'conversations/create_conversations' => {'id': 'escrow-chat'},
              'conversations/get_conversation_participant/escrow-chat' => [
                {'user_id': 'provider', 'username': 'Provider'},
              ],
              _ => const <WorkspaceRow>[],
            };
            handler.resolve(Response(requestOptions: options, data: response));
          },
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workspaceApiProvider.overrideWithValue(
              WorkspaceApi(workspace, 'access'),
            ),
            jobContractsProvider.overrideWith((ref) async => [held]),
            jobContractProvider.overrideWith((ref, id) async => held),
            currentUserIdProvider.overrideWith(
              (ref) async => providerView ? 'provider' : 'client',
            ),
          ],
          child: _app(
            mode,
            const Scaffold(body: JobContractsList(escrowHub: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('TOTAL HELD IN ESCROW'), findsOneWidget);
      expect(find.text('1 Active Contract'), findsOneWidget);
      expect(find.text('Work submitted'), findsOneWidget);
      expect(find.byIcon(Icons.shield_outlined), findsNothing);
      expect(
        tester
            .widget<Text>(find.text('Protected by DGE Smart Escrow'))
            .style
            ?.fontSize,
        11,
      );
      expect(
        find.widgetWithText(CircleAvatar, providerView ? 'C' : 'P'),
        findsOneWidget,
      );
      final heldChip = find.widgetWithText(ChoiceChip, 'Held');
      expect(tester.getSize(heldChip).height, 36);
      expect(
        find.descendant(of: heldChip, matching: find.text('1')),
        findsOneWidget,
      );
      await tester.tap(heldChip);
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(heldChip).selectedColor, dgeGold);
      await tester.binding.setSurfaceSize(const Size(320, 680));
      await tester.pumpAndSettle();
      final badgeText = find.text('Held in Escrow');
      final badge = find.ancestor(
        of: badgeText,
        matching: find.byType(FittedBox),
      );
      final viewContract = find.widgetWithText(FilledButton, 'View Contract');
      final paragraph = tester.renderObject<RenderParagraph>(badgeText);
      final lines = paragraph
          .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 14),
          )
          .map((box) => box.top)
          .toSet();
      expect(lines, hasLength(1));
      expect(
        tester.getRect(viewContract).right,
        closeTo(tester.getRect(badge).right, 0.1),
      );
      await tester.tap(viewContract);
      await tester.pumpAndSettle();
      expect(find.text('Contract Summary'), findsOneWidget);
      expect(find.text('Platform Escrow Vault'), findsOneWidget);
      final summarySheet = find.byType(BottomSheet);
      Finder summaryText(String text) =>
          find.descendant(of: summarySheet, matching: find.text(text));
      final amountLabel = summaryText('ESCROW AMOUNT');
      final status = summaryText('Work submitted · Awaiting approval');
      final message = summaryText('Message');
      expect(
        tester
            .widget<FilledButton>(
              find.ancestor(of: message, matching: find.byType(FilledButton)),
            )
            .style
            ?.backgroundColor
            ?.resolve({}),
        dgeGold,
      );
      final details = summaryText('Job Details');
      expect(summaryText(providerView ? 'Client' : 'Provider'), findsWidgets);
      expect(tester.widget<Text>(status).maxLines, 1);
      expect(tester.widget<Text>(message).maxLines, 1);
      expect(
        tester.getTopLeft(amountLabel).dy,
        lessThan(tester.getTopLeft(status).dy),
      );
      expect(tester.getCenter(message).dy, tester.getCenter(details).dy);
      expect(
        tester.getTopLeft(summaryText('DGE Smart Escrow Guarantee')).dy,
        greaterThan(tester.getBottomLeft(details).dy),
      );
      await tester.tap(details);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpAndSettle();
      expect(find.text('Escrow Contract Details'), findsOneWidget);
      final contractId = find.text('46f63b1a…af356b');
      expect(tester.widget<Text>(contractId).maxLines, 1);
      expect(tester.widget<Text>(contractId).style?.fontFamily, 'monospace');
      final messenger = tester.binding.defaultBinaryMessenger;
      String? copied;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final copyContract = find.byTooltip('Copy contract ID');
      await tester.ensureVisible(copyContract);
      await tester.tap(copyContract);
      await tester.pumpAndSettle();
      expect(copied, held.id);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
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
      expect(find.text('ESCROW STAGE FLOW'), findsOneWidget);
      expect(find.text('Awaiting Review'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      expect(
        find.text(
          providerView ? 'Work Submitted' : 'Approve & Release Payment',
        ),
        findsOneWidget,
      );
      final timelineSurface = tester
          .element(find.text('Funds Held'))
          .findAncestorWidgetOfExactType<Material>()!;
      expect(timelineSurface.color, Colors.white);
      expect(timelineSurface.elevation, 0);
      expect(
        tester
            .element(find.text('Awaiting Review'))
            .findAncestorWidgetOfExactType<Material>(),
        same(timelineSurface),
      );
      final stageCard = find
          .ancestor(
            of: find.text('Funds Held'),
            matching: find.byType(Material),
          )
          .first;
      expect(
        find.descendant(
          of: stageCard,
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsNWidgets(2),
      );
      final stageNodes = tester.widgetList<CircleAvatar>(
        find.descendant(of: stageCard, matching: find.byType(CircleAvatar)),
      );
      expect(
        stageNodes.where((node) => node.backgroundColor == dgeGold),
        hasLength(3),
      );
      final messageProvider = find.byTooltip('Message provider');
      if (providerView) {
        expect(messageProvider, findsNothing);
      } else {
        await tester.ensureVisible(messageProvider);
        await tester.pumpAndSettle();
        await tester.tap(messageProvider);
        await tester.pumpAndSettle();
        expect(requestedChat?['recipient_id'], 'provider');
        expect(find.text('No messages yet.'), findsOneWidget);
        await tester.tap(find.byTooltip('Close conversation'));
        await tester.pumpAndSettle();
        expect(find.text('Escrow Contract Details'), findsOneWidget);
      }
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
      expect(find.text('No Escrow Contracts Found'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('negotiation breakdown overlays navigation in $mode', (
      tester,
    ) async {
      await _phone(tester);
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/'));
      addTearDown(dio.close);
      var offerReads = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            if (request.path == 'price_negotiation/') offerReads++;
            handler.resolve(
              Response<Object?>(
                requestOptions: request,
                data: switch (request.path) {
                  'users/me' => {'id': 'buyer'},
                  'posted_jobs/listing' => {
                    'title': 'Commercial office renovation',
                  },
                  'escrow/escrows/' => [
                    {
                      'id': 'escrow-1',
                      'payment_negotiation_id': 'offer',
                      'status': 'held',
                    },
                  ],
                  'price_negotiation/' => [
                    {
                      'id': 'offer',
                      'initiator_id': 'seller',
                      'receiver_id': 'buyer',
                      'status': 'accepted',
                      'posted_job_id': 'listing',
                      'services': {
                        'name': 'Provider service',
                        'user_id': 'seller',
                      },
                      'initiator': {'username': 'Rehack'},
                      'proposed_price_cents': 500000,
                      'payment_method': 'platform',
                      'message': 'I need this project.',
                      'created_at': '2026-11-05T12:00:00Z',
                    },
                  ],
                  _ => const <WorkspaceRow>[],
                },
              ),
            );
          },
        ),
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      final haptics = <Object?>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      var browsed = false;
      const navigation = ValueKey('test-dashboard-navigation');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workspaceApiProvider.overrideWithValue(WorkspaceApi(dio, 'token')),
          ],
          child: _app(
            mode,
            NegotiationsPage(
              navigation: const SizedBox(key: navigation, height: 81),
              onBrowseJobs: () => browsed = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No Outgoing Negotiations'), findsOneWidget);
      expect(
        tester.getSize(find.widgetWithText(FilledButton, 'Apply Job')).height,
        34,
      );
      expect(offerReads, 1);
      await tester.drag(find.byType(RefreshIndicator), const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(offerReads, 2);
      await tester.tap(find.text('Browse Open Jobs'));
      expect(browsed, isTrue);
      await tester.tap(find.text('Incoming Offers (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Commercial office renovation'), findsOneWidget);
      expect(find.text('Provider service'), findsNothing);
      expect(find.text('I need this project.'), findsOneWidget);
      expect(find.text('Platform Escrow • Nov 5, 2026'), findsOneWidget);
      expect(find.text('NGN 5,000.00'), findsOneWidget);
      final navBottom = tester.getBottomLeft(find.byKey(navigation)).dy;
      await tester.tap(find.byTooltip('Negotiation details'));
      await tester.pumpAndSettle();
      expect(find.text('Negotiation Breakdown'), findsOneWidget);
      expect(find.text('Agreed price'), findsOneWidget);
      expect(find.text('Message Provider').hitTestable(), findsOneWidget);
      expect(
        tester.getBottomLeft(find.byType(BottomSheet)).dy,
        closeTo(navBottom, .1),
      );
      final sheet = find.byType(BottomSheet);
      final sheetRect = tester.getRect(sheet);
      Finder inSheet(String label) =>
          find.descendant(of: sheet, matching: find.text(label));
      expect(inSheet('NGN 5,000.00'), findsOneWidget);
      expect(inSheet('Rehack'), findsOneWidget);
      expect(find.widgetWithText(CircleAvatar, 'R'), findsOneWidget);
      expect(inSheet('Provider'), findsOneWidget);
      expect(inSheet('View Contract').hitTestable(), findsOneWidget);
      expect(
        tester
            .widgetList<CircleAvatar>(
              find.descendant(of: sheet, matching: find.byType(CircleAvatar)),
            )
            .where((avatar) => avatar.backgroundColor == dgeGold),
        hasLength(3),
      );
      expect(haptics, [
        'HapticFeedbackType.lightImpact',
        'HapticFeedbackType.lightImpact',
      ]);
      await tester.dragFrom(
        sheetRect.topCenter.translate(0, 20),
        const Offset(0, 400),
      );
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(find.text('Incoming Offers (1)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ride booking sheet fits at 390 px in $mode', (tester) async {
      await _phone(tester);
      await tester.pumpWidget(
        ProviderScope(child: _app(mode, const Scaffold(body: RideBooking()))),
      );
      expect(
        find.byTooltip('Use current location').hitTestable(),
        findsOneWidget,
      );
      expect(find.text('See Available Drivers').hitTestable(), findsOneWidget);
      expect(find.text('Pickup latitude'), findsNothing);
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
