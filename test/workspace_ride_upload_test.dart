import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dge_app/features/workspace/data/ride_tracking.dart';
import 'package:dge_app/features/workspace/presentation/ride_booking.dart';
import 'package:dge_app/features/workspace/presentation/workspace_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('reviews a selected driver before posting a ride', (
    tester,
  ) async {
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
              data: options.method == 'GET'
                  ? [
                      {
                        'driver_id': 'driver-1',
                        'driver_name': 'Test Driver',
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
        ],
        child: const MaterialApp(home: Scaffold(body: RideBooking())),
      ),
    );
    for (final (label, value) in [
      ('Pickup latitude', '6.5'),
      ('Pickup longitude', '3.4'),
      ('Destination latitude', '6.6'),
      ('Destination longitude', '3.5'),
    ]) {
      await tester.enterText(find.widgetWithText(TextField, label), value);
    }
    await tester.ensureVisible(find.text('Find Drivers'));
    await tester.tap(find.text('Find Drivers'));
    await tester.pumpAndSettle();
    expect(requests.single.uri.path, '/v1/drivers/nearby');
    expect(requests.single.queryParameters, {
      'latitude': 6.5,
      'longitude': 3.4,
    });
    await tester.tap(find.text('Test Driver'));
    await tester.tap(find.text('Review Ride'));
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));
    await tester.tap(find.text('Request Ride'));
    await tester.pumpAndSettle();
    expect(requests.last.data, {
      'pickup_lat': 6.5,
      'pickup_lng': 3.4,
      'dropoff_lat': 6.6,
      'dropoff_lng': 3.5,
      'driver_id': 'driver-1',
    });
  });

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
