import 'package:dge_app/features/workspace/data/ride_directions.dart';
import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test(
    'requests and parses a route with an authenticated relative endpoint',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://backend.example/v1/'));
      addTearDown(dio.close);
      final requests = <RequestOptions>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            handler.resolve(
              Response<Object?>(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'code': 'Ok',
                  'routes': [
                    {
                      'geometry': {
                        'coordinates': [
                          [3.4, 6.5],
                          [3.5, 6.6],
                        ],
                      },
                      'distance': 1500,
                      'duration': 310,
                      'legs': [
                        {
                          'steps': [
                            {
                              'name': 'Marina Road',
                              'distance': 500,
                              'maneuver': {
                                'type': 'turn',
                                'modifier': 'right',
                                'location': [3.4, 6.5],
                              },
                            },
                          ],
                        },
                      ],
                    },
                  ],
                },
              ),
            );
          },
        ),
      );
      final directions = await fetchRideDirections(
        WorkspaceApi(dio, 'access'),
        'routing/drive',
        const LatLng(6.5, 3.4),
        const LatLng(6.6, 3.5),
      );
      expect(requests.single.uri.path, '/v1/routing/drive');
      expect(requests.single.method, 'POST');
      expect(requests.single.headers['Authorization'], 'Bearer access');
      expect(requests.single.data, {
        'origin': {'latitude': 6.5, 'longitude': 3.4},
        'destination': {'latitude': 6.6, 'longitude': 3.5},
      });
      expect(directions.points.last, const LatLng(6.6, 3.5));
      expect(directions.meters, 1500);
      expect(
        directions.maneuvers.single.instruction,
        'Turn right · Marina Road',
      );
    },
  );

  test('rejects unusable route data and cross-origin endpoints', () {
    expect(rideRoutingPath('https://elsewhere.example/route'), isNull);
    expect(rideRoutingPath('../routing/drive'), isNull);
    expect(rideRoutingPath('//elsewhere.example'), isNull);
    expect(
      () => parseRideDirections({'code': 'NoRoute'}),
      throwsA(isA<WorkspaceFailure>()),
    );
    expect(
      () => parseRideDirections({'code': 'Ok', 'routes': <Object>[]}),
      throwsA(isA<WorkspaceFailure>()),
    );
  });
}
