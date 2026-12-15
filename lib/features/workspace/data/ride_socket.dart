import 'dart:convert';

import 'ride_tracking.dart';
import 'workspace_api.dart';
import 'workspace_socket.dart';

typedef RideSocketEvent = ({
  String type,
  String? tripId,
  String? driverId,
  DriverPosition? position,
  num? counterFare,
});

Uri? rideSocketUri(String apiBase, String token, {String websocketBase = ''}) {
  if (token.isEmpty) return null;
  final api = Uri.tryParse(websocketBase.isEmpty ? apiBase : websocketBase);
  if (api == null ||
      (websocketBase.isEmpty ? api.scheme != 'https' : api.scheme != 'wss') ||
      api.host.isEmpty ||
      api.userInfo.isNotEmpty ||
      api.hasQuery ||
      api.hasFragment) {
    return null;
  }

  return api.replace(
    scheme: 'wss',
    path: '${api.path.replaceFirst(RegExp(r'/+$'), '')}/chat/ws',
    queryParameters: {'token': token},
  );
}

RideSocketEvent? decodeRideSocketEvent(Object? message, DateTime receivedAt) {
  if (message is! String) return null;
  Object? json;
  try {
    json = jsonDecode(message);
  } on FormatException {
    return null;
  }
  if (json is! WorkspaceRow || json['type'] is! String) return null;
  final type = json['type']! as String;
  final tripId = json['trip_id'] is String ? json['trip_id']! as String : null;
  final driverId = json['driver_id'] is String
      ? json['driver_id']! as String
      : null;
  if (type == 'location_update') {
    final point = readCoordinates(json['lat'], json['lng']);
    return point == null
        ? null
        : (
            type: type,
            tripId: tripId,
            driverId: driverId,
            position: (point: point, updatedAt: receivedAt),
            counterFare: null,
          );
  }
  if (type == 'ride_counter_offer') {
    final fare = json['counter_fare'];
    if (tripId == null ||
        tripId.isEmpty ||
        fare is! num ||
        !fare.isFinite ||
        fare <= 0) {
      return null;
    }
    return (
      type: type,
      tripId: tripId,
      driverId: driverId,
      position: null,
      counterFare: fare,
    );
  }
  if (type == 'ride_request' && (tripId == null || tripId.isEmpty)) return null;
  if (!const {
    'ride_request',
    'ride_accepted',
    'ride_cancelled',
    'ride_request_timeout',
    'ride_completed',
    'driver_arrived',
    'trip_start_requested',
    'trip_started',
  }.contains(type)) {
    return null;
  }
  return (
    type: type,
    tripId: tripId,
    driverId: driverId,
    position: null,
    counterFare: null,
  );
}

DriverPosition? positionForRide(
  RideSocketEvent event,
  WorkspaceRow trip,
  String? viewerId,
) {
  if (viewerId == null ||
      viewerId != trip['rider_id'] ||
      trip['id'] is! String ||
      !tracksAssignedDriver(trip['status']) ||
      (event.tripId == null && event.driverId == null) ||
      (event.tripId != null && event.tripId != trip['id']) ||
      (event.driverId != null && event.driverId != trip['driver_id'])) {
    return null;
  }
  return event.position;
}

Stream<RideSocketEvent> watchRideSocket(Uri uri) =>
    watchWorkspaceSocket<RideSocketEvent>(
      uri,
      room: 'driving_global',
      decode: (message) => decodeRideSocketEvent(message, DateTime.now()),
    );
