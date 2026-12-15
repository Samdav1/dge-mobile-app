import 'package:latlong2/latlong.dart';

import 'ride_tracking.dart';
import 'workspace_api.dart';

typedef RideManeuver = ({String instruction, LatLng point, num? meters});

typedef RideDirections = ({
  List<LatLng> points,
  List<RideManeuver> maneuvers,
  num? meters,
  num? seconds,
});

double? rideRouteProgress(List<LatLng> points, LatLng position) {
  if (points.length < 2) return null;
  const distance = Distance(roundResult: false);
  var total = 0.0;
  var closest = double.infinity;
  var travelled = 0.0;
  for (var index = 1; index < points.length; index++) {
    final start = points[index - 1];
    final end = points[index];
    final length = distance(start, end);
    if (length == 0) continue;
    final fromStart = distance(start, position);
    final fromEnd = distance(end, position);
    final fraction =
        ((fromStart * fromStart + length * length - fromEnd * fromEnd) /
                (2 * length * length))
            .clamp(0.0, 1.0);
    final projected = LatLng(
      start.latitude + (end.latitude - start.latitude) * fraction,
      start.longitude + (end.longitude - start.longitude) * fraction,
    );
    final offset = distance(projected, position);
    if (offset < closest) {
      closest = offset;
      travelled = total + fraction * length;
    }
    total += length;
  }
  return total > 0 && closest <= 150 ? travelled / total : null;
}

String? rideRoutingPath(String value) {
  if (value.isEmpty ||
      !RegExp(r'^[A-Za-z0-9_-]+(?:/[A-Za-z0-9_-]+)*$').hasMatch(value)) {
    return null;
  }
  return value;
}

Future<RideDirections> fetchRideDirections(
  WorkspaceApi api,
  String path,
  LatLng origin,
  LatLng destination,
) async {
  final endpoint = rideRoutingPath(path);
  if (endpoint == null) {
    throw const WorkspaceFailure(
      'In-app routing is unavailable on this build.',
    );
  }
  final response = await api.write(
    endpoint,
    data: {
      'origin': {'latitude': origin.latitude, 'longitude': origin.longitude},
      'destination': {
        'latitude': destination.latitude,
        'longitude': destination.longitude,
      },
    },
  );
  return parseRideDirections(response);
}

RideDirections parseRideDirections(WorkspaceRow? body) {
  if (body?['code'] != 'Ok') {
    throw const WorkspaceFailure('No driving route was returned.');
  }
  final route = _objects(body?['routes']).firstOrNull;
  final geometry = route?['geometry'];
  final coordinates = geometry is WorkspaceRow ? geometry['coordinates'] : null;
  final rawPoints = coordinates is List<Object?>
      ? coordinates.map(_point).toList()
      : <LatLng?>[];
  final rawManeuvers = [
    for (final leg in _objects(route?['legs']))
      for (final step in _objects(leg['steps'])) _maneuver(step),
  ];
  if (rawPoints.length < 2 ||
      rawPoints.contains(null) ||
      rawManeuvers.isEmpty ||
      rawManeuvers.contains(null)) {
    throw const WorkspaceFailure('The server returned incomplete directions.');
  }
  return (
    points: rawPoints.nonNulls.toList(),
    maneuvers: rawManeuvers.nonNulls.toList(),
    meters: _measurement(route?['distance']),
    seconds: _measurement(route?['duration']),
  );
}

RideManeuver? _maneuver(WorkspaceRow step) {
  final maneuver = step['maneuver'];
  if (maneuver is! WorkspaceRow) return null;
  final point = _point(maneuver['location']);
  if (point == null) return null;
  final modifier = maneuver['modifier'];
  final left = modifier is String && modifier.endsWith('left');
  final right = modifier is String && modifier.endsWith('right');
  final direction = left
      ? 'left'
      : right
      ? 'right'
      : '';
  final exit = maneuver['exit'];
  final instruction = switch (maneuver['type']) {
    'arrive' => 'Arrive at the stop',
    'depart' => 'Head out',
    'roundabout' || 'rotary' when exit is int && exit > 0 =>
      'At the roundabout, take exit $exit',
    'roundabout' || 'rotary' => 'Enter the roundabout',
    'exit roundabout' || 'exit rotary' => 'Exit the roundabout',
    'on ramp' => 'Take the entry ramp',
    'off ramp' => 'Take the exit ramp',
    'merge' => 'Merge',
    'fork' when direction.isNotEmpty => 'Keep $direction at the fork',
    _ when modifier == 'uturn' => 'Make a U-turn',
    _ when direction.isNotEmpty => 'Turn $direction',
    _ => 'Continue straight',
  };
  final road = step['name'];
  return (
    instruction:
        road is String && road.trim().isNotEmpty && maneuver['type'] != 'arrive'
        ? '$instruction · ${road.trim()}'
        : instruction,
    point: point,
    meters: _measurement(step['distance']),
  );
}

Iterable<WorkspaceRow> _objects(Object? value) =>
    value is List<Object?> ? value.whereType<WorkspaceRow>() : const [];

num? _measurement(Object? value) =>
    value is num && value.isFinite && value >= 0 ? value : null;

LatLng? _point(Object? value) => value is List<Object?> && value.length >= 2
    ? readCoordinates(value[1], value[0])
    : null;
