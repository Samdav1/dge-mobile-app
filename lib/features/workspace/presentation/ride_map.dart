import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as google;
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_app_bar.dart';
import '../data/google_ride_maps.dart';

typedef RideDriverPin = ({String id, String label, LatLng point});

const _carAsset = 'assets/rides/car_marker.png';
const _carSize = Size(48, 58);

class RideMap extends StatefulWidget {
  const RideMap({
    this.pickup,
    this.destination,
    this.center,
    this.driver,
    this.nearbyDrivers = const [],
    this.driverLabel = 'Last reported driver position',
    this.route = const [],
    this.onTap,
    this.onDriverTap,
    this.onViewportChanged,
    this.height,
    super.key,
  });

  static const _tiles = String.fromEnvironment('DGE_MAP_TILE_URL');
  static const _darkTiles = String.fromEnvironment('DGE_MAP_DARK_TILE_URL');
  static const _attribution = String.fromEnvironment('DGE_MAP_ATTRIBUTION');
  static const defaultCenter = LatLng(6.5244, 3.3792);

  static bool get _rasterConfigured =>
      _tiles.startsWith('https://') && _attribution.isNotEmpty;

  static bool get configured => googleRideMapEnabled || _rasterConfigured;

  final LatLng? pickup;
  final LatLng? destination;
  final LatLng? center;
  final LatLng? driver;
  final List<RideDriverPin> nearbyDrivers;
  final String driverLabel;
  final List<LatLng> route;
  final ValueChanged<LatLng>? onTap;
  final ValueChanged<String>? onDriverTap;
  final ValueChanged<LatLng>? onViewportChanged;
  final double? height;

  @override
  State<RideMap> createState() => _RideMapState();
}

class _RideMapState extends State<RideMap> {
  static final _carIcon = google.AssetMapBitmap(
    _carAsset,
    width: _carSize.width,
    height: _carSize.height,
  );
  final _controller = MapController();
  google.GoogleMapController? _googleController;
  LatLng? _cameraCenter;
  bool? _dark;
  LatLng? _bearingOrigin;
  double _driverBearing = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dark ??= Theme.of(context).brightness == Brightness.dark;
  }

  @override
  void didUpdateWidget(covariant RideMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final point = widget.driver;
    final origin = _bearingOrigin ?? oldWidget.driver;
    if (point == null || origin == null) {
      _bearingOrigin = point;
      _driverBearing = 0;
    } else if (const Distance().as(LengthUnit.Meter, origin, point) >= 10) {
      _driverBearing = (const Distance().bearing(origin, point) + 360) % 360;
      _bearingOrigin = point;
    } else {
      _bearingOrigin ??= origin;
    }
    final firstRoute = oldWidget.route.isEmpty && widget.route.isNotEmpty;
    final firstDriver = oldWidget.driver == null && widget.driver != null;
    if ((firstRoute || firstDriver) && widget.onTap == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _recenter(_points);
      });
    }
  }

  List<LatLng> get _points => {
    ...[widget.pickup, widget.destination, widget.driver].nonNulls,
    ...widget.nearbyDrivers.map((driver) => driver.point),
    ...widget.route,
  }.toList();

  google.LatLng _googlePoint(LatLng point) =>
      google.LatLng(point.latitude, point.longitude);

  Future<void> _fitGoogle(List<LatLng> points) async {
    final controller = _googleController;
    if (controller == null || points.isEmpty) return;
    var south = points.first.latitude;
    var west = points.first.longitude;
    var north = south;
    var east = west;
    for (final point in points.skip(1)) {
      if (point.latitude < south) south = point.latitude;
      if (point.latitude > north) north = point.latitude;
      if (point.longitude < west) west = point.longitude;
      if (point.longitude > east) east = point.longitude;
    }
    if (south == north && west == east || east - west > 180) {
      await controller.animateCamera(
        google.CameraUpdate.newLatLngZoom(_googlePoint(points.first), 15),
      );
      return;
    }
    await controller.animateCamera(
      google.CameraUpdate.newLatLngBounds(
        google.LatLngBounds(
          southwest: google.LatLng(south, west),
          northeast: google.LatLng(north, east),
        ),
        34,
      ),
    );
  }

  google.Marker _marker(
    String id,
    LatLng point,
    String label,
    double hue, {
    bool car = false,
    double rotation = 0,
    VoidCallback? onTap,
  }) => google.Marker(
    markerId: google.MarkerId(id),
    position: _googlePoint(point),
    onTap: onTap,
    consumeTapEvents: onTap != null,
    zIndexInt: car ? 1 : 0,
    flat: car,
    rotation: rotation,
    infoWindow: google.InfoWindow(title: label),
    anchor: car ? const Offset(.5, .5) : const Offset(.5, 1),
    icon: car ? _carIcon : google.BitmapDescriptor.defaultMarkerWithHue(hue),
  );

  Marker _rasterCar(
    LatLng point,
    String label, {
    double rotation = 0,
    VoidCallback? onTap,
  }) {
    final image = Transform.rotate(
      angle: rotation * math.pi / 180,
      child: Image.asset(
        _carAsset,
        width: _carSize.width,
        height: _carSize.height,
        excludeFromSemantics: true,
      ),
    );
    return Marker(
      point: point,
      width: _carSize.width,
      height: _carSize.height,
      child: Tooltip(
        message: label,
        child: onTap == null
            ? image
            : Semantics(
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTap,
                  child: image,
                ),
              ),
      ),
    );
  }

  Widget _nativeMap(List<LatLng> points) => Stack(
    children: [
      Positioned.fill(
        child: google.GoogleMap(
          initialCameraPosition: google.CameraPosition(
            target: _googlePoint(
              widget.center ?? points.firstOrNull ?? RideMap.defaultCenter,
            ),
            zoom: points.isEmpty ? 12 : 15,
          ),
          style: _dark == true ? _darkStyle : null,
          mapToolbarEnabled: false,
          myLocationButtonEnabled: false,
          zoomControlsEnabled: false,
          onMapCreated: (controller) {
            _googleController = controller;
            if (points.length > 1 &&
                widget.onTap == null &&
                widget.onViewportChanged == null) {
              unawaited(_fitGoogle(points));
            }
          },
          onCameraMove: widget.onViewportChanged == null
              ? null
              : (position) => _cameraCenter = LatLng(
                  position.target.latitude,
                  position.target.longitude,
                ),
          onCameraIdle: () {
            if (_cameraCenter case final center?) {
              widget.onViewportChanged?.call(center);
            }
          },
          onTap: widget.onTap == null
              ? null
              : (point) =>
                    widget.onTap!(LatLng(point.latitude, point.longitude)),
          markers: {
            if (widget.pickup case final point?)
              _marker('pickup', point, 'Pickup', 43),
            if (widget.destination case final point?)
              _marker('destination', point, 'Destination', 0),
            if (widget.driver case final point?)
              _marker(
                'driver',
                point,
                widget.driverLabel,
                43,
                car: true,
                rotation: _driverBearing,
              ),
            for (final driver in widget.nearbyDrivers)
              _marker(
                'nearby-${driver.id}',
                driver.point,
                driver.label,
                43,
                car: true,
                onTap: widget.onDriverTap == null
                    ? null
                    : () => widget.onDriverTap!(driver.id),
              ),
          },
          polylines: {
            if (widget.route.length > 1)
              google.Polyline(
                polylineId: const google.PolylineId('driving-route'),
                points: widget.route.map(_googlePoint).toList(),
                color: dgeGold,
                width: 4,
                startCap: google.Cap.roundCap,
                endCap: google.Cap.roundCap,
                jointType: google.JointType.round,
              ),
          },
        ),
      ),
      if (points.isNotEmpty)
        PositionedDirectional(
          end: 10,
          bottom: 26,
          child: IconButton.filledTonal(
            onPressed: () => _fitGoogle(points),
            icon: const Icon(Icons.my_location, size: 18),
            tooltip: 'Recenter map',
          ),
        ),
    ],
  );

  static const _darkStyle = '''
[
  {"elementType":"geometry","stylers":[{"color":"#202124"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#202124"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#b3b6bb"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#3c4043"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#585149"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#141e2a"}]},
  {"featureType":"poi","elementType":"labels.icon","stylers":[{"visibility":"off"}]}
]
''';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _recenter(List<LatLng> points) {
    if (points.isEmpty) return;
    if (googleRideMapEnabled) {
      unawaited(_fitGoogle(points));
      return;
    }
    _controller.fitCamera(
      CameraFit.coordinates(
        coordinates: points,
        padding: const EdgeInsets.all(34),
        maxZoom: 15,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final points = _points;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: widget.height ?? (widget.onTap == null ? 270 : 370),
        child: googleRideMapEnabled
            ? _nativeMap(points)
            : FlutterMap(
                mapController: _controller,
                options: MapOptions(
                  backgroundColor: Theme.of(context)
                      .colorScheme
                      .surfaceContainer,
                  initialCenter:
                      widget.center ??
                      points.firstOrNull ??
                      RideMap.defaultCenter,
                  initialZoom: 12,
                  initialCameraFit:
                      widget.onTap == null &&
                          widget.onViewportChanged == null &&
                          points.length > 1
                      ? CameraFit.coordinates(
                          coordinates: points,
                          padding: const EdgeInsets.all(34),
                          maxZoom: 15,
                        )
                      : null,
                  onTap: widget.onTap == null
                      ? null
                      : (_, point) => widget.onTap!(point),
                  onMapEvent: (event) {
                    if (event is MapEventMoveEnd) {
                      widget.onViewportChanged?.call(event.camera.center);
                    }
                  },
                ),
                children: [
                  if (RideMap._rasterConfigured)
                    TileLayer(
                      urlTemplate:
                          _dark == true &&
                              RideMap._darkTiles.startsWith('https://')
                          ? RideMap._darkTiles
                          : RideMap._tiles,
                      userAgentPackageName: 'com.dge.app',
                    ),
                  if (widget.route.length > 1)
                    PolylineLayer(
                      polylines: [
                        Polyline(
                          points: widget.route,
                          color: dgeGold,
                          strokeWidth: 4,
                        ),
                      ],
                    ),
                  MarkerLayer(
                    markers: [
                      if (widget.pickup case final point?)
                        Marker(
                          point: point,
                          child: const Tooltip(
                            message: 'Pickup',
                            child: Icon(Icons.location_on, color: dgeGold),
                          ),
                        ),
                      if (widget.destination case final point?)
                        Marker(
                          point: point,
                          child: const Tooltip(
                            message: 'Destination',
                            child: Icon(Icons.flag, color: Color(0xFF423E34)),
                          ),
                        ),
                      for (final driver in widget.nearbyDrivers)
                        _rasterCar(
                          driver.point,
                          driver.label,
                          onTap: widget.onDriverTap == null
                              ? null
                              : () => widget.onDriverTap!(driver.id),
                        ),
                      if (widget.driver case final point?)
                        _rasterCar(
                          point,
                          widget.driverLabel,
                          rotation: _driverBearing,
                        ),
                    ],
                  ),
                  if (points.isNotEmpty)
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 0, 18),
                        child: IconButton.filledTonal(
                          onPressed: () => _recenter(points),
                          icon: const Icon(Icons.my_location, size: 18),
                          tooltip: 'Recenter map',
                        ),
                      ),
                    ),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: ColoredBox(
                      color: Theme.of(context).colorScheme.surface,
                      child: Text(
                        RideMap._rasterConfigured
                            ? RideMap._attribution
                            : 'Street map unavailable',
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
