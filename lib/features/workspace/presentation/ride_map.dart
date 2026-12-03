import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

class RideMap extends StatelessWidget {
  const RideMap({
    this.pickup,
    this.destination,
    this.driver,
    this.driverLabel = 'Last reported driver position',
    this.route = const [],
    this.onTap,
    this.height,
    super.key,
  });

  static const _tiles = String.fromEnvironment('DGE_MAP_TILE_URL');
  static const _attribution = String.fromEnvironment('DGE_MAP_ATTRIBUTION');

  static bool get configured =>
      _tiles.startsWith('https://') && _attribution.isNotEmpty;

  final LatLng? pickup;
  final LatLng? destination;
  final LatLng? driver;
  final String driverLabel;
  final List<LatLng> route;
  final ValueChanged<LatLng>? onTap;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final points = {
      ...[pickup, destination, driver].nonNulls,
      ...route,
    }.toList();
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: height ?? (onTap == null ? 270 : 370),
        child: FlutterMap(
          options: MapOptions(
            initialCenter: points.firstOrNull ?? const LatLng(6.5244, 3.3792),
            initialZoom: 12,
            initialCameraFit: onTap == null && points.length > 1
                ? CameraFit.coordinates(
                    coordinates: points,
                    padding: const EdgeInsets.all(34),
                    maxZoom: 15,
                  )
                : null,
            onTap: onTap == null ? null : (_, point) => onTap!(point),
          ),
          children: [
            TileLayer(urlTemplate: _tiles, userAgentPackageName: 'com.dge.app'),
            if (route.length > 1)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: route,
                    color: Theme.of(context).colorScheme.primary,
                    strokeWidth: 5,
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                if (pickup case final point?)
                  Marker(
                    point: point,
                    child: const Tooltip(
                      message: 'Pickup',
                      child: Icon(Icons.location_on, color: Colors.green),
                    ),
                  ),
                if (destination case final point?)
                  Marker(
                    point: point,
                    child: const Tooltip(
                      message: 'Destination',
                      child: Icon(Icons.flag, color: Colors.red),
                    ),
                  ),
                if (driver case final point?)
                  Marker(
                    point: point,
                    child: Tooltip(
                      message: driverLabel,
                      child: const Icon(Icons.local_taxi, color: Colors.blue),
                    ),
                  ),
              ],
            ),
            Align(
              alignment: Alignment.bottomRight,
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surface,
                child: const Text(_attribution),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
