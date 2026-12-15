import 'package:latlong2/latlong.dart';

import 'workspace_api.dart';

typedef DriverPosition = ({LatLng point, DateTime updatedAt});

bool tracksAssignedDriver(Object? status) => const {
  'en_route',
  'active',
  'arrived',
  'awaiting_confirmation',
  'in_progress',
}.contains(status);

LatLng? readCoordinates(Object? latitude, Object? longitude) {
  if (latitude is! num ||
      longitude is! num ||
      !latitude.isFinite ||
      !longitude.isFinite ||
      latitude.abs() > 90 ||
      longitude.abs() > 180) {
    return null;
  }
  return LatLng(latitude.toDouble(), longitude.toDouble());
}

Future<DriverPosition?> readAssignedDriverPosition(
  WorkspaceApi api,
  WorkspaceRow trip,
  String? viewerId,
) async {
  final id = trip['driver_user_id'];
  if (viewerId == null ||
      viewerId != trip['rider_id'] ||
      id is! String ||
      id.isEmpty ||
      !tracksAssignedDriver(trip['status'])) {
    return null;
  }
  if (trip['driver_location'] case {
    'lat': final num latitude,
    'lng': final num longitude,
    'updated_at': final String stamp,
  }) {
    final point = readCoordinates(latitude, longitude);
    final updatedAt = DateTime.tryParse(stamp);
    if (point != null && updatedAt != null) {
      return (point: point, updatedAt: updatedAt);
    }
  }
  if (trip.containsKey('driver_location')) return null;
  final rows = await api.list(
    'location/locations/user/${Uri.encodeComponent(id)}',
  );
  DriverPosition? latest;
  for (final row in rows) {
    if (row['location_type'] != 'current' || row['user_id'] != id) continue;
    final point = readCoordinates(row['lat'], row['lon']);
    final updatedAt = DateTime.tryParse(row['updated_at']?.toString() ?? '');
    if (point != null &&
        updatedAt != null &&
        (latest == null || updatedAt.isAfter(latest.updatedAt))) {
      latest = (point: point, updatedAt: updatedAt);
    }
  }
  return latest;
}

Uri rideNavigationUrl(LatLng destination) =>
    Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': '${destination.latitude},${destination.longitude}',
      'travelmode': 'driving',
      'dir_action': 'navigate',
    });
