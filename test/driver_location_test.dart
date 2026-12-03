import 'dart:async';

import 'package:dge_app/features/workspace/data/driver_location.dart';
import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dge_app/features/workspace/presentation/driver_location_control.dart';
import 'package:dge_app/features/workspace/presentation/workspace_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

const trip = <String, Object?>{
  'id': 'ride-id',
  'rider_id': 'rider-id',
  'driver_user_id': 'driver-id',
  'status': 'in_progress',
};

void main() {
  test(
    'publishes only when the signed-in user is the assigned active driver',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
      addTearDown(dio.close);
      final requests = <RequestOptions>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            handler.resolve(
              Response<Object?>(requestOptions: options, statusCode: 200),
            );
          },
        ),
      );
      final api = WorkspaceApi(dio, 'fake-token');
      const point = LatLng(6.5, 3.4);
      await publishDriverPosition(api, trip, 'rider-id', point);
      await publishDriverPosition(
        api,
        {...trip, 'status': 'completed'},
        'driver-id',
        point,
      );
      await publishDriverPosition(
        api,
        trip,
        'driver-id',
        const LatLng(200, 3.4),
      );
      expect(requests, isEmpty);
      await publishDriverPosition(api, trip, 'driver-id', point);
      expect(requests.single.uri.path, '/v1/drivers/ping');
      expect(requests.single.method, 'POST');
      expect(requests.single.data, {
        'latitude': 6.5,
        'longitude': 3.4,
        'is_available': false,
      });
    },
  );

  testWidgets('asks for consent, sends a location, and stops in background', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final locations = StreamController<Position>.broadcast();
    addTearDown(locations.close);
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
    addTearDown(dio.close);
    final requests = <RequestOptions>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          handler.resolve(
            Response<Object?>(requestOptions: options, statusCode: 200),
          );
        },
      ),
    );
    var streamOpened = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceApiProvider.overrideWithValue(
            WorkspaceApi(dio, 'fake-token'),
          ),
          driverPositionStreamProvider.overrideWithValue(() async {
            streamOpened = true;
            return locations.stream;
          }),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: DriverLocationControl(
              trip: trip,
              viewerId: 'driver-id',
              refreshing: false,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(streamOpened, isFalse);
    expect(requests, isEmpty);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(streamOpened, isTrue);
    locations.add(
      Position(
        longitude: 3.4,
        latitude: 6.5,
        timestamp: DateTime.now(),
        accuracy: 10,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(requests, hasLength(1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 15));
    expect(requests, hasLength(1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.textContaining('Location sharing stopped'), findsOneWidget);
  });
}
