import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'google_ride_maps.dart';
import 'ride_tracking.dart';
import 'workspace_api.dart';

const _mobileChannel = MethodChannel('dge.app/mobile');

bool get deviceRideSearchSupported =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

Future<List<RidePlace>> searchDeviceRidePlaces(String query) async {
  try {
    final results = await _mobileChannel
        .invokeListMethod<Object?>('searchRideAddress', query)
        .timeout(const Duration(seconds: 10));
    return [
      for (final result in results ?? const <Object?>[])
        if (result
            case {
              'label': final String label,
              'latitude': final num latitude,
              'longitude': final num longitude,
            }
            when label.trim().isNotEmpty)
          if (readCoordinates(latitude, longitude) case final point?)
            (point: point, label: label.trim()),
    ];
  } on PlatformException catch (error) {
    if (error.code == 'geocoder_unavailable') {
      throw const WorkspaceFailure(
        'Address lookup is unavailable on this device.',
      );
    }
  } on MissingPluginException {
    throw const WorkspaceFailure(
      'Address lookup is unavailable on this device.',
    );
  } on TimeoutException {
    throw const WorkspaceFailure('Address lookup timed out. Try again.');
  }
  throw const WorkspaceFailure('Could not look up that address. Try again.');
}
