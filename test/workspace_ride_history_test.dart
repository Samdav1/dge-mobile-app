import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dge_app/features/workspace/presentation/ride_history.dart';
import 'package:dge_app/features/workspace/presentation/ride_ui.dart';
import 'package:dge_app/features/workspace/presentation/workspace_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('trip history summarizes fares and opens full receipts', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(340, 690));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const pickup = 'Ikotun 102213, Lagos, Lagos, Nigeria';
    const destination = 'LASU Main Rd, Ojo 102101, Nigeria';
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/'));
    addTearDown(dio.close);
    final requests = <String>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request.path);
          final rows = switch (request.path) {
            'drivers/trips/my/rider' => [
              {
                'id': 'ride-1',
                'requested_at': '2026-12-15T12:00:00Z',
                'pickup_address': pickup,
                'dropoff_address': destination,
                'status': 'completed',
                'estimated_fare': 1250,
                'final_fare': 1000,
              },
            ],
            'drivers/trips/my/driver' => [
              {
                'id': 'ride-2',
                'requested_at': '2026-11-05T12:00:00Z',
                'pickup_address': 'Ikeja, Lagos, Nigeria',
                'dropoff_address': 'Agege, Lagos, Nigeria',
                'status': 'cancelled',
                'estimated_fare': 2500,
              },
            ],
            _ => throw StateError(request.path),
          };
          handler.resolve(
            Response<Object?>(requestOptions: request, data: rows),
          );
        },
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceApiProvider.overrideWithValue(WorkspaceApi(dio, 'token')),
        ],
        child: const MaterialApp(home: Scaffold(body: RideHistory())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ikotun, Lagos'), findsOneWidget);
    expect(tester.widget<Text>(find.text('Ikotun, Lagos')).maxLines, 1);
    expect(find.text('LASU Main Rd, Ojo'), findsOneWidget);
    expect(find.text('₦1,000'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text(pickup), findsNothing);
    expect(find.textContaining('Dec 15'), findsOneWidget);

    await tester.tap(find.text('Ikotun, Lagos'));
    await tester.pumpAndSettle();
    final receipt = find.ancestor(
      of: find.text('Trip Receipt'),
      matching: find.byType(RideDrawer),
    );
    expect(find.text(pickup), findsOneWidget);
    expect(find.text('₦1,000.00'), findsOneWidget);
    expect(find.text('Rate This Ride'), findsOneWidget);
    await tester.tap(
      find.descendant(of: receipt, matching: find.byTooltip('Close')),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('As Driver'));
    await tester.pumpAndSettle();
    expect(find.text('Cancelled'), findsOneWidget);
    expect(find.text('₦2,500'), findsOneWidget);
    await tester.tap(find.byTooltip('Refresh trip history'));
    await tester.pumpAndSettle();
    expect(requests, [
      'drivers/trips/my/rider',
      'drivers/trips/my/driver',
      'drivers/trips/my/driver',
    ]);
    expect(tester.takeException(), isNull);
  });
}
