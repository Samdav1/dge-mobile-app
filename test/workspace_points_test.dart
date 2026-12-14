import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dge_app/features/workspace/presentation/points_page.dart';
import 'package:dge_app/features/workspace/presentation/workspace_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('keeps a gateway purchase pending until the API verifies it', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(340, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
    addTearDown(dio.close);
    final writes = <RequestOptions>[];
    var pending = false;
    var verified = false;
    var checks = 0;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.method == 'POST') writes.add(options);
          if (options.path == 'points/buy/initiate') pending = true;
          if (options.path == 'points/buy/verify/points-ref') {
            checks++;
            verified = checks > 1;
          }
          const checkout = 'https://checkout.monnify.com/example';
          handler.resolve(
            Response<Object?>(
              requestOptions: options,
              statusCode: 200,
              data: switch (options.path) {
                'points/me' => {
                  'balance': verified ? 16 : 6,
                  'rate_per_point': 100,
                  'wallet_balance_naira': 0,
                  'equivalent_naira': verified ? 1600 : 600,
                  'min_purchase_points': 1,
                  'signup_bonus_points': 10,
                  'transactions': [
                    if (pending)
                      {
                        'points': 10,
                        'naira_amount': 1000,
                        'type': 'purchase_gateway',
                        'status': verified ? 'successful' : 'pending',
                        'description': 'Purchased through Monnify',
                        'reference': 'points-ref',
                        'payment_link': checkout,
                      },
                  ],
                },
                'points/buy/initiate' => {
                  'success': true,
                  'reference': 'points-ref',
                  'points': 10,
                  'amount_naira': 1000,
                  'payment_link': checkout,
                },
                'points/buy/verify/points-ref' => {
                  'success': verified,
                  'status': verified ? 'successful' : 'pending',
                },
                _ => null,
              },
            ),
          );
        },
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceApiProvider.overrideWithValue(WorkspaceApi(dio, 'token')),
        ],
        child: const MaterialApp(home: DgePointsPage()),
      ),
    );
    await tester.pumpAndSettle();
    final refresh = tester.getRect(find.byTooltip('Refresh points'));
    final rate = tester.getRect(find.text('₦100 / pt'));
    final fund = tester.getRect(
      find.ancestor(
        of: find.text('Fund'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      ),
    );
    expect(refresh.right, inInclusiveRange(304, 308));
    expect(refresh.left - rate.right, inInclusiveRange(0, 24));
    expect(refresh.right - fund.right, inInclusiveRange(0, 16));
    expect(
      tester.getRect(find.widgetWithText(FilledButton, 'Continue')).right,
      closeTo(324, 1),
    );

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Continue'), findsNothing);
    await tester.tap(find.text('Buy Points'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+10'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Insufficient wallet balance'), findsOneWidget);
    await tester.tap(find.text('Continue to Monnify'));
    await tester.pumpAndSettle();
    expect(writes.single.path, 'points/buy/initiate');
    expect(writes.single.data, {'points': 10});

    await tester.tap(find.text('Verify Payment'));
    await tester.pumpAndSettle();
    expect(find.textContaining('awaiting confirmation'), findsOneWidget);
    expect(verified, isFalse);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Purchase · Pending'), findsOneWidget);
    expect(find.text('+10 PTS'), findsNothing);
    await tester.tap(find.text('Purchased through Monnify'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verify Payment'));
    await tester.pumpAndSettle();

    expect(verified, isTrue);
    expect(find.text('+10 PTS'), findsOneWidget);
    expect(find.text('Purchase · Pending'), findsNothing);
    expect(writes.map((request) => request.path), [
      'points/buy/initiate',
      'points/buy/verify/points-ref',
      'points/buy/verify/points-ref',
    ]);
    expect(tester.takeException(), isNull);
  });
}
