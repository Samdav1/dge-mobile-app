import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'ride_directions.dart';
import 'ride_tracking.dart';
import 'workspace_api.dart';

typedef RidePlace = ({LatLng point, String label});
typedef RidePrediction = ({String id, String label});

const _mapKey = String.fromEnvironment('DGE_GOOGLE_MAPS_KEY');
const _compiledRidesKey = String.fromEnvironment('DGE_GOOGLE_RIDES_KEY');
const _mobileChannel = MethodChannel('dge.app/mobile');
final String _androidSha = const String.fromEnvironment(
  'DGE_GOOGLE_ANDROID_SHA1',
).replaceAll(':', '').toUpperCase();
final _sha1Format = RegExp(r'^[0-9A-F]{40}$');
bool _iosMapsReady = false;
bool? _androidMapsReady;
String _webKey = _compiledRidesKey;

Future<void> initializeGoogleRideMaps() async {
  if (kIsWeb) return;
  _androidMapsReady = null;
  _iosMapsReady = false;
  _webKey = _compiledRidesKey;
  try {
    if (defaultTargetPlatform == TargetPlatform.android) {
      final config = await _mobileChannel.invokeMapMethod<String, Object?>(
        'androidMapsConfiguration',
      );
      _androidMapsReady = config?['mapEnabled'] == true;
      final localKey = config?['ridesKey'];
      if (_webKey.isEmpty && localKey is String) {
        _webKey = localKey.trim();
      }
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      _iosMapsReady =
          await _mobileChannel.invokeMethod<bool>(
            'initializeGoogleMaps',
            _mapKey,
          ) ??
          false;
    }
  } on PlatformException {
    // Keep the configured Dart values when the platform bridge is unavailable.
  } on MissingPluginException {
    // Platform channels may be absent in isolated tests.
  }
}

bool get googleRideMapEnabled =>
    !kIsWeb &&
    ((defaultTargetPlatform == TargetPlatform.android &&
            (_androidMapsReady ?? _mapKey.isNotEmpty)) ||
        (defaultTargetPlatform == TargetPlatform.iOS && _iosMapsReady));

bool get googleRideServicesConfigured =>
    !kIsWeb &&
    _webKey.isNotEmpty &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

final ridePlacesProvider = Provider<GoogleRideMaps?>((ref) {
  if (!googleRideServicesConfigured) return null;
  final client = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 10),
      followRedirects: false,
    ),
  );
  ref.onDispose(() => client.close(force: true));
  return GoogleRideMaps(client);
});

String ridePlaceSession() {
  final random = Random.secure();
  return base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
}

class GoogleRideMaps {
  GoogleRideMaps(Dio client) : _client = client;

  final Dio _client;
  Future<Map<String, String>>? _identityHeaders;

  Future<Map<String, String>> _readIdentity() async {
    final package = await PackageInfo.fromPlatform();
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return {'X-Ios-Bundle-Identifier': package.packageName};
    }
    final installedSha = await _mobileChannel.invokeMethod<String>(
      'signingCertificateSha1',
    );
    final sha = installedSha ?? _androidSha;
    if (!_sha1Format.hasMatch(sha)) {
      throw const WorkspaceFailure(
        'Google Maps could not identify this build.',
      );
    }
    return {'X-Android-Package': package.packageName, 'X-Android-Cert': sha};
  }

  Future<Map<String, String>> _identity() async {
    try {
      return await (_identityHeaders ??= _readIdentity());
    } on Exception {
      _identityHeaders = null;
      throw const WorkspaceFailure(
        'Google Maps could not identify this build.',
      );
    }
  }

  Future<WorkspaceRow> _request(
    String url,
    String fields, {
    Object? data,
    Map<String, dynamic>? query,
  }) async {
    try {
      final identity = await _identity();
      final response = await _client.request<WorkspaceRow>(
        url,
        data: data,
        queryParameters: query,
        options: Options(
          method: data == null ? 'GET' : 'POST',
          headers: {
            'X-Goog-Api-Key': _webKey,
            'X-Goog-FieldMask': fields,
            ...identity,
          },
        ),
      );
      return response.data ?? {};
    } on DioException {
      throw const WorkspaceFailure(
        'Google Maps is unavailable. Try again shortly.',
      );
    }
  }

  Future<List<RidePrediction>> search(
    String input,
    String session, {
    LatLng? near,
  }) async {
    final body = await _request(
      'https://places.googleapis.com/v1/places:autocomplete',
      'suggestions.placePrediction.placeId,'
          'suggestions.placePrediction.text.text',
      data: {
        'input': input,
        'sessionToken': session,
        if (near != null)
          'locationBias': {
            'circle': {'center': _coordinates(near), 'radius': 25000.0},
          },
      },
    );
    return [
      for (final suggestion in _rows(body['suggestions']))
        if (suggestion['placePrediction'] case final WorkspaceRow prediction)
          if (prediction['placeId'] case final String id)
            if (prediction['text'] case {'text': final String label}
                when label.isNotEmpty)
              (id: id, label: label),
    ];
  }

  Future<RidePlace> place(RidePrediction prediction, String session) async {
    final body = await _request(
      'https://places.googleapis.com/v1/places/${Uri.encodeComponent(prediction.id)}',
      'location,formattedAddress',
      query: {'sessionToken': session},
    );
    final point = _point(body['location']);
    if (point == null) {
      throw const WorkspaceFailure('That place has no map location.');
    }
    final label = body['formattedAddress'];
    return (
      point: point,
      label: label is String && label.isNotEmpty ? label : prediction.label,
    );
  }

  Future<String?> address(LatLng point) async {
    final body = await _request(
      'https://geocode.googleapis.com/v4/geocode/location',
      'results.formattedAddress',
      query: {
        'location.latitude': point.latitude,
        'location.longitude': point.longitude,
      },
    );
    final label = _rows(body['results']).firstOrNull?['formattedAddress'];
    return label is String && label.isNotEmpty ? label : null;
  }

  Future<RideDirections> directions(LatLng origin, LatLng destination) async {
    final body = await _request(
      'https://routes.googleapis.com/directions/v2:computeRoutes',
      'routes.distanceMeters,routes.duration,routes.polyline.encodedPolyline,'
          'routes.legs.steps.startLocation,routes.legs.steps.distanceMeters,'
          'routes.legs.steps.navigationInstruction.instructions',
      data: {
        'origin': {
          'location': {'latLng': _coordinates(origin)},
        },
        'destination': {
          'location': {'latLng': _coordinates(destination)},
        },
        'travelMode': 'DRIVE',
        'routingPreference': 'TRAFFIC_AWARE',
      },
    );
    return parseGoogleRideDirections(body);
  }
}

Iterable<WorkspaceRow> _rows(Object? value) =>
    value is List ? value.whereType<WorkspaceRow>() : const [];
Map<String, double> _coordinates(LatLng point) => {
  'latitude': point.latitude,
  'longitude': point.longitude,
};
LatLng? _point(Object? value) => value is WorkspaceRow
    ? readCoordinates(value['latitude'], value['longitude'])
    : null;

num? _nonnegative(Object? value) =>
    value is num && value.isFinite && value >= 0 ? value : null;

RideDirections parseGoogleRideDirections(WorkspaceRow body) {
  final route = _rows(body['routes']).firstOrNull;
  final polyline = route?['polyline'];
  final duration = route?['duration'];
  final points =
      polyline is WorkspaceRow && polyline['encodedPolyline'] is String
      ? decodeRidePolyline(polyline['encodedPolyline']! as String)
      : <LatLng>[];
  if (points.length < 2) {
    throw const WorkspaceFailure('No driving route was returned.');
  }
  final maneuvers = <RideManeuver>[
    for (final leg in _rows(route?['legs']))
      for (final step in _rows(leg['steps']))
        if (step['startLocation'] case {'latLng': final Object location})
          if (_point(location) case final point?)
            if (step['navigationInstruction'] case {
              'instructions': final String instruction,
            })
              (
                point: point,
                instruction: instruction,
                meters: _nonnegative(step['distanceMeters']),
              ),
  ];
  return (
    points: points,
    maneuvers: maneuvers,
    meters: _nonnegative(route?['distanceMeters']),
    seconds: duration is String && duration.endsWith('s')
        ? _nonnegative(num.tryParse(duration.substring(0, duration.length - 1)))
        : null,
  );
}

List<LatLng> decodeRidePolyline(String encoded) {
  final points = <LatLng>[];
  var index = 0;
  var lat = 0;
  var lng = 0;
  int delta() {
    var result = 0;
    for (var shift = 0; shift <= 30 && index < encoded.length; shift += 5) {
      final value = encoded.codeUnitAt(index++) - 63;
      if (value < 0 || value > 63) break;
      result |= (value & 31) << shift;
      if (value < 32) return (result & 1) == 0 ? result >> 1 : ~(result >> 1);
    }
    throw const WorkspaceFailure('The map returned an invalid route.');
  }

  while (index < encoded.length) {
    lat += delta();
    lng += delta();
    final point = readCoordinates(lat / 100000, lng / 100000);
    if (point == null) {
      throw const WorkspaceFailure('The map returned an invalid route.');
    }
    points.add(point);
  }
  return points;
}
