import 'package:dge_app/features/workspace/data/google_ride_maps.dart';
import 'package:dge_app/features/workspace/data/ride_directions.dart';
import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dge_app/features/workspace/data/ride_tracking.dart';
import 'package:dge_app/features/workspace/presentation/incoming_ride_drawer.dart';
import 'package:dge_app/features/workspace/presentation/ride_booking.dart';
import 'package:dge_app/features/workspace/presentation/ride_map.dart';
import 'package:dge_app/features/workspace/presentation/ride_ui.dart';
import 'package:dge_app/features/workspace/presentation/rides_page.dart';
import 'package:dge_app/features/workspace/presentation/workspace_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Google Places sessions use URL-safe tokens within the API limit', () {
    final first = ridePlaceSession();
    expect(first, matches(RegExp(r'^[A-Za-z0-9_-]{1,36}$')));
    expect(ridePlaceSession(), isNot(first));
  });

  testWidgets('looks up pickup and destination without Google keys', (
    tester,
  ) async {
    const channel = MethodChannel('dge.app/mobile');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final lookups = <String>[];
    messenger.setMockMethodCallHandler(channel, (message) async {
      expect(message.method, 'searchRideAddress');
      final query = message.arguments! as String;
      lookups.add(query);
      return switch (query) {
        'Unlisted Street' => const <Object?>[],
        'Ikeja, Lagos' => [
          {
            'label': 'Ikeja, Lagos, Nigeria',
            'latitude': 6.6,
            'longitude': 3.35,
          },
        ],
        'Maryland, Lagos' => [
          {
            'label': 'Maryland, Lagos, Nigeria',
            'latitude': 6.57,
            'longitude': 3.37,
          },
        ],
        _ => throw StateError('Unexpected address: $query'),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
    addTearDown(dio.close);
    final requests = <RequestOptions>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request);
          handler.resolve(
            Response<Object?>(
              requestOptions: request,
              data: const <WorkspaceRow>[],
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceApiProvider.overrideWithValue(WorkspaceApi(dio, 'token')),
          ridePlacesProvider.overrideWithValue(null),
        ],
        child: const MaterialApp(home: Scaffold(body: RideBooking())),
      ),
    );
    await tester.tap(find.text('Choose pickup'));
    await tester.pumpAndSettle();
    expect(find.text('Choose Pickup'), findsOneWidget);
    expect(find.text('Set pin on map'), findsNothing);
    final input = find.byType(TextField);
    await tester.enterText(input, 'Unlisted Street');
    await tester.pump(const Duration(milliseconds: 300));
    expect(lookups, isEmpty);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.textContaining('No matching places'), findsOneWidget);
    await tester.enterText(input, 'Ikeja, Lagos');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ikeja, Lagos, Nigeria'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Where to?'));
    await tester.pumpAndSettle();
    await tester.enterText(input, 'Maryland, Lagos');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maryland, Lagos, Nigeria'));
    await tester.pumpAndSettle();
    expect(find.text('Maryland, Lagos, Nigeria'), findsOneWidget);
    await tester.tap(find.text('See Available Drivers'));
    await tester.pumpAndSettle();
    expect(lookups, ['Unlisted Street', 'Ikeja, Lagos', 'Maryland, Lagos']);
    expect(requests.single.path, 'drivers/nearby');
    expect(requests.single.queryParameters['latitude'], 6.6);
    expect(requests.single.queryParameters['longitude'], 3.35);
  });

  testWidgets('books from GPS and a Google place with a fare offer', (
    tester,
  ) async {
    final requests = <RequestOptions>[];
    var profileReads = 0;
    final placesDio = Dio();
    addTearDown(placesDio.close);
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
    addTearDown(dio.close);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.uri.path.endsWith('/public-profile')) {
            profileReads++;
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
                        'latitude': 6.53,
                        'longitude': 3.42,
                        'car_name': 'City Van',
                        'distance_km': .3,
                        'supported_vehicles': ['van'],
                        'is_online': true,
                        'is_available': true,
                        'is_booked': false,
                      },
                      {
                        'driver_id': 'busy-driver',
                        'driver_name': 'Booked Driver',
                        'latitude': 6.51,
                        'longitude': 3.43,
                        'supported_vehicles': ['van'],
                        'is_online': true,
                        'is_available': true,
                        'is_booked': true,
                      },
                      for (var i = 0; i < 80; i++)
                        {
                          'driver_id': 'extra-$i',
                          'driver_name': 'Extra driver $i',
                          'distance_km': 1 + i / 100,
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
    expect(find.text('Suggested GPS pickup'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Use this pickup'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, 'Use current location'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use this pickup'));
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
    expect(find.text('Registered plate LSD-482-KJ · Silver'), findsNothing);
    expect(
      tester.widget<RideMap>(find.byType(RideMap)).nearbyDrivers.single.id,
      'driver-1',
    );
    expect(profileReads, 0);
    expect(find.text('Test Driver'), findsOneWidget);
    expect(find.text('Extra driver 5'), findsNothing);
    final more = find.text('Show more drivers');
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Extra driver 5'), findsOneWidget);
    expect(find.text('Extra driver 11'), findsNothing);
    expect(profileReads, 0);
    final driverList = tester.widget<ListView>(
      find.ancestor(
        of: find.text('Extra driver 5'),
        matching: find.byType(ListView),
      ),
    );
    driverList.controller!.jumpTo(0);
    await tester.pumpAndSettle();
    final marker = find.byTooltip('Test Driver');
    final markerImage = tester.widget<Image>(
      find.descendant(of: marker, matching: find.byType(Image)),
    );
    expect(markerImage.image, const AssetImage('assets/rides/car_marker.png'));
    await tester.tap(marker);
    await tester.pumpAndSettle();
    expect(find.text('Nearby Driver'), findsOneWidget);
    expect(profileReads, 1);
    expect(find.text('Registered plate LSD-482-KJ · Silver'), findsOneWidget);
    expect(find.text('Estimated fare'), findsOneWidget);
    await tester.tap(find.text('Select & Review Ride'));
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));
    await tester.ensureVisible(find.text('Negotiate'));
    await tester.tap(find.text('Negotiate'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '3450.50');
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

  for (final action in ['cancel', 'complete']) {
    testWidgets('shows the $action outcome after a successful API update', (
      tester,
    ) async {
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/'));
      addTearDown(dio.close);
      final isComplete = action == 'complete';
      final viewer = isComplete ? 'driver' : 'rider';
      final terminal = isComplete ? 'completed' : 'cancelled';
      final trip = <String, Object?>{
        'id': 'trip',
        'rider_id': 'rider',
        'driver_id': 'car',
        'driver_user_id': 'driver',
        'status': isComplete ? 'in_progress' : 'active',
        'pickup_address': 'Ikeja',
        'dropoff_address': 'Maryland',
        'pickup_lat': 6.6,
        'pickup_lng': 3.35,
        'dropoff_lat': 6.57,
        'dropoff_lng': 3.37,
        'accepted_at': DateTime.now()
            .subtract(const Duration(minutes: 2))
            .toIso8601String(),
        'driver_location': {
          'lat': 6.59,
          'lng': 3.36,
          'updated_at': DateTime.now().toIso8601String(),
        },
      };
      var finished = false;
      final mutations = <String>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            final data = switch (request.path) {
              'drivers/trips/active' => finished ? null : trip,
              'users/me' => {'id': viewer},
              'drivers/trips/trip' => {
                ...trip,
                'status': terminal,
                'final_fare': 2500,
              },
              'drivers/trips/trip/cancel' ||
              'drivers/trips/trip/complete' => () {
                mutations.add(request.path);
                finished = true;
                return {'id': 'trip', 'status': terminal, 'final_fare': 2500};
              }(),
              _ => null,
            };
            handler.resolve(
              Response<Object?>(requestOptions: request, data: data),
            );
          },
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
      expect(find.byType(RideMap), findsOneWidget);
      if (!isComplete) {
        expect(
          tester.widget<RideMap>(find.byType(RideMap)).driver,
          const LatLng(6.59, 3.36),
        );
      }
      expect(find.textContaining('Since acceptance'), findsOneWidget);
      final details = find.text(
        isComplete ? 'View Trip Details' : 'Track Driver',
      );
      await tester.ensureVisible(details);
      await tester.tap(details);
      await tester.pumpAndSettle();
      await tester.tap(find.text(isComplete ? 'Complete Ride' : 'Cancel Ride'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(mutations, ['drivers/trips/trip/$action']);
      expect(
        find.text(isComplete ? 'Trip Completed' : 'Ride Cancelled'),
        findsOneWidget,
      );
      if (isComplete) {
        expect(find.text('Final fare · ₦2,500.00'), findsOneWidget);
      }
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('rider must submit and can retry feedback after completion', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/'));
    addTearDown(dio.close);
    const trip = {
      'id': 'feedback-trip',
      'rider_id': 'rider',
      'driver_id': 'car',
      'driver_user_id': 'driver',
      'driver_name': 'Rehack',
      'status': 'in_progress',
      'pickup_address': 'Ikeja',
      'dropoff_address': 'Maryland',
    };
    var completed = false;
    final reviews = <Object?>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          if (request.path == 'drivers/trips/feedback-trip/review') {
            reviews.add(request.data);
            if (reviews.length == 1) {
              handler.reject(
                DioException.badResponse(
                  statusCode: 500,
                  requestOptions: request,
                  response: Response(requestOptions: request, statusCode: 500),
                ),
              );
              return;
            }
          }
          final body = switch (request.path) {
            'users/me' => {'id': 'rider'},
            'drivers/trips/active' => completed ? null : trip,
            'drivers/trips/feedback-trip' => {
              ...trip,
              'status': 'completed',
              'final_fare': 2500,
            },
            'drivers/trips/feedback-trip/review' => {'status': 'success'},
            _ => throw StateError(request.path),
          };
          handler.resolve(Response(requestOptions: request, data: body));
        },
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
    final details = find.text('View Trip Details');
    await tester.ensureVisible(details);
    await tester.tap(details);
    await tester.pumpAndSettle();
    completed = true;
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    final submit = find.widgetWithText(FilledButton, 'Submit Feedback');
    expect(find.text('Trip Completed'), findsOneWidget);
    expect(find.text('Final fare · ₦2,500.00'), findsOneWidget);
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(submit, findsOneWidget);
    final stars = find.byTooltip('5 stars');
    await tester.ensureVisible(stars);
    await tester.tap(stars);
    await tester.pump();
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    final input = find.byType(TextField);
    await tester.ensureVisible(input);
    await tester.enterText(input, '  A smooth ride.  ');
    await tester.pump();
    expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(reviews, hasLength(1));
    expect(
      find.text('Could not complete the request. Try again.'),
      findsOneWidget,
    );
    expect(find.text('Excellent'), findsOneWidget);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(reviews, List.filled(2, {'rating': 5, 'comment': 'A smooth ride.'}));
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Thanks for sharing your feedback.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('measures progress along a road route and ignores distant fixes', () {
    const route = [LatLng(6.6, 3.35), LatLng(6.6, 3.36), LatLng(6.6, 3.37)];
    expect(rideRouteProgress(route, const LatLng(6.6, 3.36)), closeTo(.5, .01));
    expect(rideRouteProgress(route, const LatLng(7, 3.36)), isNull);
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
