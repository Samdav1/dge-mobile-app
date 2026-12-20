import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dge_app/features/workspace/presentation/negotiations_page.dart';
import 'package:dge_app/features/workspace/presentation/workspace_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final accepting in [true, false]) {
    testWidgets('${accepting ? 'Accept' : 'Decline'} shows a safe error card', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/'));
      addTearDown(dio.close);
      var offerReads = 0;
      final updates = <Object?>[];
      const privateDetail = 'Database error with internal details';
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            if (request.path == 'price_negotiation/offer') {
              updates.add(request.data);
              handler.reject(
                DioException.badResponse(
                  statusCode: accepting ? 402 : 404,
                  requestOptions: request,
                  response: Response<Object?>(
                    requestOptions: request,
                    statusCode: accepting ? 402 : 404,
                    data: {'detail': privateDetail},
                  ),
                ),
              );
              return;
            }
            if (request.path == 'price_negotiation/') offerReads++;
            handler.resolve(
              Response<Object?>(
                requestOptions: request,
                data: switch (request.path) {
                  'users/me' => {'id': 'buyer'},
                  'price_negotiation/' => [
                    {
                      'id': 'offer',
                      'initiator_id': 'seller',
                      'receiver_id': 'buyer',
                      'status': 'pending',
                      'services': {'name': 'Gardening', 'user_id': 'seller'},
                      'initiator': {'username': 'Gardener'},
                      'proposed_price_cents': 15000,
                      'payment_method': 'platform',
                      'created_at': '2026-01-01T00:00:00Z',
                    },
                  ],
                  _ => const <Object?>[],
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
          child: const MaterialApp(home: NegotiationsPage()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Incoming Offers (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Negotiation details'));
      await tester.pumpAndSettle();
      final action = find.text(accepting ? 'Accept Offer' : 'Decline Offer');
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      await tester.tap(action);
      await tester.pumpAndSettle();

      final confirm = find.text(
        accepting ? 'Confirm Acceptance' : 'Confirm Decline',
      );
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      final expectedError = accepting
          ? 'Insufficient wallet balance'
          : 'This offer could not be found. Refresh to see the latest offers.';
      expect(find.text(expectedError).hitTestable(), findsOneWidget);
      expect(find.text(privateDetail), findsNothing);
      expect(confirm, findsNothing);
      await tester.tap(find.text('Refresh offers'));
      await tester.pumpAndSettle();
      expect(offerReads, 2);
      expect(updates, [
        {
          'status': accepting ? 'accepted' : 'rejected',
          if (accepting) 'payment_method': 'platform',
        },
      ]);
      expect(tester.takeException(), isNull);
    });
  }
}
