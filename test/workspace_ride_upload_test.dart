import 'package:dge_app/features/workspace/data/google_ride_maps.dart';
import 'package:dge_app/features/workspace/data/ride_directions.dart';
import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dge_app/features/workspace/data/ride_tracking.dart';
import 'package:dge_app/features/workspace/presentation/incoming_ride_drawer.dart';
import 'package:dge_app/features/workspace/presentation/ride_booking.dart';
import 'package:dge_app/features/workspace/presentation/ride_ui.dart';
import 'package:dge_app/features/workspace/presentation/rides_page.dart';
import 'package:dge_app/features/workspace/presentation/workspace_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('books from GPS and a Google place with a fare offer', (
    tester,
  ) async {
    final requests = <RequestOptions>[];
    final placesDio = Dio();
    addTearDown(placesDio.close);
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
    addTearDown(dio.close);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.uri.path.endsWith('/public-profile')) {
            handler.resolve(
              Response<Object?>(
                requestOptions: options,
                statusCode: 200,
                data: {'plate_number': 'LSD-482-KJ', 'car_color': 'Silver'},
              ),
            );
            return;
          }
          requests.add(options);
          handler.resolve(
            Response<Object?>(
              requestOptions: options,
              statusCode: 200,
              data: options.method == 'GET'
                  ? [
                      {
                        'driver_id': 'driver-1',
                        'driver_name': 'Test Driver',
                        'car_name': 'City Van',
                        'supported_vehicles': ['van'],
                        'is_online': true,
                        'is_available': true,
                        'is_booked': false,
                      },
                    ]
                  : {'id': 'trip-1'},
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceApiProvider.overrideWithValue(WorkspaceApi(dio, 'token')),
          ridePickupProvider.overrideWithValue(
            () async => const LatLng(6.5, 3.4),
          ),
          ridePlacesProvider.overrideWithValue(_TestRideMaps(placesDio)),
        ],
        child: const MaterialApp(home: Scaffold(body: RideBooking())),
      ),
    );
    await tester.tap(find.byTooltip('Use current location'));
    await tester.pumpAndSettle();
    expect(find.text('GPS Pickup'), findsOneWidget);
    await tester.tap(find.text('Where to?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Airport');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Airport Terminal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Van'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('See Available Drivers'));
    await tester.pumpAndSettle();
    expect(requests.single.uri.path, '/v1/drivers/nearby');
    expect(requests.single.queryParameters, {
      'latitude': 6.5,
      'longitude': 3.4,
      'include_all': false,
      'radius': 5,
    });
    expect(find.text('Registered plate LSD-482-KJ · Silver'), findsOneWidget);
    await tester.tap(find.text('Test Driver'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review Ride'));
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));
    await tester.ensureVisible(find.text('Negotiate'));
    await tester.tap(find.text('Negotiate'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Your offer (NGN)'),
      '3450.50',
    );
    await tester.tap(find.text('Use Fare Offer'));
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));
    expect(find.text('₦3,450.50'), findsOneWidget);
    await tester.tap(find.text('Book Ride'));
    await tester.pumpAndSettle();
    expect(requests.last.data, {
      'pickup_lat': 6.5,
      'pickup_lng': 3.4,
      'dropoff_lat': 6.6,
      'dropoff_lng': 3.5,
      'pickup_address': 'GPS Pickup',
      'dropoff_address': 'Airport Terminal',
      'driver_id': 'driver-1',
      'vehicle_type': 'van',
      'negotiated_fare': 3450.50,
    });
  });

  testWidgets('en-route riders see trip sharing and no driver action', (
    tester,
  ) async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
    addTearDown(dio.close);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) => handler.resolve(
          Response<Object?>(
            requestOptions: options,
            statusCode: 200,
            data: switch (options.uri.path) {
              '/v1/drivers/trips/active' => {
                'id': 'ride-2',
                'status': 'en_route',
                'driver_id': 'vehicle-profile',
                'driver_user_id': 'driver-user',
                'rider_id': 'rider-user',
                'driver_name': 'Test Driver',
                'pickup_address': 'Airport Terminal',
                'dropoff_address': 'City Hotel',
                'ride_pin': '0392',
                'distance_km': 0.0,
                'estimated_fare': 4500,
              },
              '/v1/users/me' => {'id': 'rider-user'},
              '/v1/drivers/vehicle-profile/public-profile' => {
                'plate_number': 'LSD-482-KJ',
                'car_name': 'Toyota',
                'car_model': 'Camry',
              },
              _ => const <Object?>[],
            },
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceApiProvider.overrideWithValue(WorkspaceApi(dio, 'token')),
        ],
        child: const MaterialApp(home: RidesPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Share Trip'), findsOneWidget);
    expect(find.text('Registered plate · LSD-482-KJ'), findsOneWidget);
    expect(find.text('PIN: 0392'), findsOneWidget);
    expect(find.text('< 0.1 km'), findsOneWidget);
    expect(find.text('I Have Arrived'), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    await tester.tap(find.text('Track Driver'));
    await tester.pumpAndSettle();
    expect(find.text('I Have Arrived'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('decodes a Google route as an open line and formats short ETA', () {
    final route = parseGoogleRideDirections({
      'routes': [
        {
          'polyline': {'encodedPolyline': '??_ibE_ibE'},
          'duration': '0s',
          'distanceMeters': 30,
        },
      ],
    });
    expect(route.points, const [LatLng(0, 0), LatLng(1, 1)]);
    expect(rideEta(route.seconds!), '< 1 min');
    expect(() => decodeRidePolyline('?'), throwsA(isA<WorkspaceFailure>()));
  });

  testWidgets(
    'a driver confirms a proposed fare through the counter endpoint',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
      addTearDown(dio.close);
      final writes = <RequestOptions>[];
      final request = <String, Object?>{
        'id': 'ride-1',
        'status': 'pending',
        'rider_id': 'rider-user',
        'driver_id': 'driver-1',
        'rider_name': 'Passenger',
        'pickup_address': 'Pickup address',
        'dropoff_address': 'Destination address',
        'estimated_fare': 5000,
        'negotiated_fare': 4500,
        'distance_km': 4.2,
      };
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.method == 'POST') writes.add(options);
            handler.resolve(
              Response<Object?>(
                requestOptions: options,
                statusCode: 200,
                data: switch (options.uri.path) {
                  '/v1/drivers/me' => {
                    'id': 'driver-1',
                    'license_status': 'verified',
                  },
                  '/v1/users/me' => {'id': 'driver-user'},
                  _ => request,
                },
              ),
            );
          },
        ),
      );
      IncomingRideResult? result;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workspaceApiProvider.overrideWithValue(WorkspaceApi(dio, 'token')),
          ],
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    result = await showRideDrawer<IncomingRideResult>(
                      context,
                      IncomingRideDrawer(request: request),
                    );
                  },
                  child: const Text('Open request'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open request'));
      await tester.pumpAndSettle();
      expect(find.text('₦4,500.00'), findsOneWidget);
      await tester.tap(find.text('Confirm Proposed Fare'));
      await tester.pumpAndSettle();
      expect(writes.single.uri.path, '/v1/drivers/trips/ride-1/counter');
      expect(writes.single.data, {'counter_fare': 4500});
      expect(result, IncomingRideResult.countered);
      expect(tester.takeException(), isNull);
    },
  );

  test('submits KYC document using the specified multipart fields', () async {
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
    const bytes = [0, 1, 2];
    await WorkspaceApi(dio, 'token').upload(
      'kyc/create_user_kyc',
      fileField: 'verification_file',
      filename: 'test.pdf',
      length: bytes.length,
      openRead: () => Stream.value(bytes),
      fields: {'id_type': 'passport', 'id_value': 'synthetic'},
    );
    final request = requests.single;
    expect(request.uri.path, '/v1/kyc/create_user_kyc');
    expect(request.headers['Authorization'], 'Bearer token');
    final form = request.data as FormData;
    expect(Map.fromEntries(form.fields), {
      'id_type': 'passport',
      'id_value': 'synthetic',
    });
    expect(form.files.single.key, 'verification_file');
    expect(form.files.single.value.filename, 'test.pdf');
  });
  test(
    'only the active rider reads the assigned driver’s current location',
    () async {
      final requests = <RequestOptions>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
      addTearDown(dio.close);
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            handler.resolve(
              Response<Object?>(
                requestOptions: options,
                statusCode: 200,
                data: [
                  {
                    'user_id': 'driver',
                    'location_type': 'home',
                    'lat': 1,
                    'lon': 2,
                    'updated_at': '2026-11-10T10:00:00Z',
                  },
                  {
                    'user_id': 'someone-else',
                    'location_type': 'current',
                    'lat': 1,
                    'lon': 2,
                    'updated_at': '2026-11-10T10:00:00Z',
                  },
                  {
                    'user_id': 'driver',
                    'location_type': 'current',
                    'lat': 6.51,
                    'lon': 3.36,
                    'updated_at': '2026-11-09T10:00:00Z',
                  },
                  {
                    'user_id': 'driver',
                    'location_type': 'current',
                    'lat': 6.5,
                    'lon': 3.4,
                    'updated_at': '2026-11-08T10:00:00Z',
                  },
                ],
              ),
            );
          },
        ),
      );
      final api = WorkspaceApi(dio, 'token');
      final trip = <String, Object?>{
        'rider_id': 'rider',
        'driver_user_id': 'driver',
        'status': 'en_route',
      };
      expect(await readAssignedDriverPosition(api, trip, 'other'), isNull);
      expect(await readAssignedDriverPosition(api, trip, 'driver'), isNull);
      expect(
        await readAssignedDriverPosition(api, {
          ...trip,
          'status': 'completed',
        }, 'rider'),
        isNull,
      );
      expect(requests, isEmpty);

      final position = await readAssignedDriverPosition(api, trip, 'rider');
      expect(requests.single.uri.path, '/v1/location/locations/user/driver');
      expect(position?.updatedAt, DateTime.utc(2026, 11, 9, 10));
      expect(position?.point.latitude, 6.51);
      final navigation = rideNavigationUrl(position!.point);
      expect(navigation.host, 'www.google.com');
      expect(navigation.queryParameters, {
        'api': '1',
        'destination': '6.51,3.36',
        'travelmode': 'driving',
        'dir_action': 'navigate',
      });
    },
  );
}

class _TestRideMaps extends GoogleRideMaps {
  _TestRideMaps(super.client);

  @override
  Future<List<RidePrediction>> search(
    String input,
    String session, {
    LatLng? near,
  }) async {
    return [(id: 'airport', label: 'Airport Terminal')];
  }

  @override
  Future<RidePlace> place(RidePrediction prediction, String session) async =>
      (point: const LatLng(6.6, 3.5), label: prediction.label);

  @override
  Future<String?> address(LatLng point) async => 'GPS Pickup';

  @override
  Future<RideDirections> directions(LatLng origin, LatLng destination) async =>
      (
        points: [origin, destination],
        maneuvers: const <RideManeuver>[],
        meters: 16000,
        seconds: 600,
      );
}
