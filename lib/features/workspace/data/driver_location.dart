import 'package:latlong2/latlong.dart';

import 'ride_tracking.dart';
import 'workspace_api.dart';

bool canShareDriverLocation(WorkspaceRow trip, String? viewerId) =>
    viewerId != null &&
    viewerId.isNotEmpty &&
    trip['driver_user_id'] == viewerId &&
    trip['id'] is String &&
    tracksAssignedDriver(trip['status']);

Future<void> publishDriverPosition(
  WorkspaceApi api,
  WorkspaceRow trip,
  String? viewerId,
  LatLng position,
) async {
  if (!canShareDriverLocation(trip, viewerId) ||
      readCoordinates(position.latitude, position.longitude) == null) {
    return;
  }
  await api.write(
    'drivers/ping',
    data: {
      'latitude': position.latitude,
      'longitude': position.longitude,
      'is_available': false,
    },
  );
}
