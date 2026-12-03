import 'package:dge_app/features/workspace/data/ride_socket.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('derives the secure frontend socket and encodes the token', () {
    final uri = rideSocketUri('https://example.test/v1/', 'a+b&c');
    expect(uri?.scheme, 'wss');
    expect(uri?.host, 'example.test');
    expect(uri?.path, '/v1/chat/ws');
    expect(uri?.queryParameters, {'token': 'a+b&c'});

    final override = rideSocketUri(
      '',
      'some-token',
      websocketBase: 'wss://realtime.example.test/',
    );
    expect(override?.host, 'realtime.example.test');
    expect(override?.path, '/chat/ws');
    expect(rideSocketUri('http://example.test', 'token'), isNull);
    expect(rideSocketUri('https://example.test', ''), isNull);
  });

  test('applies only matching active rider location events', () {
    final now = DateTime.utc(2026, 12, 1);
    final event = decodeRideSocketEvent(
      '{"type":"location_update","trip_id":"ride","driver_id":"driver",'
      '"lat":6.5,"lng":3.4}',
      now,
    )!;
    final trip = <String, Object?>{
      'id': 'ride',
      'rider_id': 'rider',
      'driver_id': 'driver',
      'status': 'en_route',
    };
    expect(positionForRide(event, trip, 'rider')?.point.latitude, 6.5);
    expect(positionForRide(event, trip, 'rider')?.updatedAt, now);
    expect(positionForRide(event, trip, 'another-user'), isNull);
    expect(positionForRide(event, {...trip, 'id': 'other'}, 'rider'), isNull);
    expect(
      positionForRide(event, {...trip, 'driver_id': 'other'}, 'rider'),
      isNull,
    );
    expect(
      positionForRide(event, {...trip, 'status': 'completed'}, 'rider'),
      isNull,
    );

    expect(decodeRideSocketEvent('invalid json', now), isNull);
    expect(
      decodeRideSocketEvent(
        '{"type":"driver_location","lat":6.5,"lng":3.4}',
        now,
      ),
      isNull,
    );
    expect(
      decodeRideSocketEvent('{"type":"location_update","lat":99,"lng":1}', now),
      isNull,
    );
    expect(
      decodeRideSocketEvent(
        '{"type":"trip_started","trip_id":"ride"}',
        now,
      )?.tripId,
      'ride',
    );
  });
  test('decodes a trip-scoped positive counteroffer', () {
    final now = DateTime.utc(2026, 12);
    final offer = decodeRideSocketEvent(
      '{"type":"ride_counter_offer","trip_id":"ride","counter_fare":1250.50}',
      now,
    );
    expect(offer?.tripId, 'ride');
    expect(offer?.counterFare, 1250.5);
    expect(
      decodeRideSocketEvent(
        '{"type":"ride_counter_offer","counter_fare":1250}',
        now,
      ),
      isNull,
    );
    expect(
      decodeRideSocketEvent(
        '{"type":"ride_counter_offer","trip_id":"ride","counter_fare":-1}',
        now,
      ),
      isNull,
    );
  });
}
