import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/button_loading_label.dart';
import '../data/ride_directions.dart';
import '../data/workspace_api.dart';
import 'ride_map.dart';
import 'workspace_ui.dart';

class RideDirectionsDrawer extends ConsumerStatefulWidget {
  const RideDirectionsDrawer({required this.destination, super.key});

  static const _path = String.fromEnvironment('DGE_RIDE_ROUTE_PATH');

  static bool get configured => rideRoutingPath(_path) != null;

  final LatLng destination;

  @override
  ConsumerState<RideDirectionsDrawer> createState() =>
      _RideDirectionsDrawerState();
}

class _RideDirectionsDrawerState extends ConsumerState<RideDirectionsDrawer>
    with WidgetsBindingObserver {
  static const _settings = LocationSettings(
    accuracy: LocationAccuracy.high,
    distanceFilter: 8,
  );

  RideDirections? _route;
  LatLng? _position;
  StreamSubscription<Position>? _locations;
  int _next = 0;
  int _nearCount = 0;
  int _generation = 0;
  bool _busy = false;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _generation++;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_locations?.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _generation++;
      unawaited(_locations?.cancel());
      _locations = null;
      if (mounted && (_busy || _route != null)) {
        setState(() {
          _busy = false;
          _feedback = 'Location updates paused. Reload to resume.';
        });
      }
    }
  }

  Future<Position> _currentPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const WorkspaceFailure(
        'Enable Location Services to get directions.',
      );
    }
    var permissions = await Geolocator.checkPermission();
    if (permissions == LocationPermission.denied) {
      permissions = await Geolocator.requestPermission();
    }
    if (permissions != LocationPermission.whileInUse &&
        permissions != LocationPermission.always) {
      throw const WorkspaceFailure('Allow location access to get directions.');
    }
    if (!mounted) throw const WorkspaceFailure('Directions closed.');
    return await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 15),
      ),
    );
  }

  Future<void> _load() async {
    if (_busy) return;
    final generation = ++_generation;
    final api = ref.read(workspaceApiProvider);
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      await _locations?.cancel();
      _locations = null;
      if (!mounted || generation != _generation) return;
      final current = await _currentPosition();
      if (!mounted ||
          generation != _generation ||
          !identical(ref.read(workspaceApiProvider), api)) {
        return;
      }
      if (current.accuracy > 70) {
        throw const WorkspaceFailure(
          'A precise location is needed for directions.',
        );
      }
      final origin = LatLng(current.latitude, current.longitude);
      final route = await fetchRideDirections(
        api,
        RideDirectionsDrawer._path,
        origin,
        widget.destination,
      );
      if (!mounted ||
          generation != _generation ||
          !identical(ref.read(workspaceApiProvider), api)) {
        return;
      }
      setState(() {
        _route = route;
        _position = origin;
        _next = route.maneuvers.length > 1 ? 1 : 0;
        _nearCount = 0;
      });

      _locations = Geolocator.getPositionStream(locationSettings: _settings)
          .listen(
            _update,
            onError: (Object error) {
              if (mounted) {
                setState(
                  () =>
                      _feedback = 'Location updates stopped. Reload to retry.',
                );
              }
            },
          );
    } on WorkspaceFailure catch (error) {
      if (mounted && generation == _generation) {
        setState(() => _feedback = error.message);
      }
    } on Exception {
      if (mounted && generation == _generation) {
        setState(() => _feedback = 'Could not load directions. Try again.');
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  void _update(Position position) {
    final route = _route;
    if (!mounted ||
        route == null ||
        position.isMocked ||
        position.accuracy > 35) {
      return;
    }
    final point = LatLng(position.latitude, position.longitude);
    final maneuver = route.maneuvers[_next];
    final distance = Geolocator.distanceBetween(
      point.latitude,
      point.longitude,
      maneuver.point.latitude,
      maneuver.point.longitude,
    );
    setState(() {
      _position = point;
      _nearCount = distance <= 40 ? _nearCount + 1 : 0;
      if (_nearCount >= 2 && _next < route.maneuvers.length - 1) {
        _next++;
        _nearCount = 0;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final route = _route;
    final colors = Theme.of(context).colorScheme;
    return WorkspaceDrawer(
      title: 'Ride Directions',
      children: [
        if (route == null)
          const Text(
            'Use your current location to get directions to the next stop.',
          ),
        if (route != null) ...[
          if (RideMap.configured)
            RideMap(
              key: ValueKey(route.points),
              destination: widget.destination,
              driver: _position,
              driverLabel: 'Your location',
              route: route.points,
            ),
          const SizedBox(height: 8),
          if (route.meters != null || route.seconds != null)
            Text(
              [
                if (route.meters case final meters?) _distance(meters),
                if (route.seconds case final seconds?)
                  '${(seconds / 60).ceil()} min',
              ].join(' · '),
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.directions_outlined, color: colors.primary),
            title: Text(route.maneuvers[_next].instruction),
            subtitle: const Text('Next instruction'),
          ),
          ExpansionTile(
            title: const Text('All Directions'),
            children: [
              for (final (index, maneuver) in route.maneuvers.indexed)
                ListTile(
                  selected: index == _next,
                  leading: Text('${index + 1}'),
                  title: Text(maneuver.instruction),
                  subtitle: maneuver.meters == null
                      ? null
                      : Text(_distance(maneuver.meters!)),
                ),
            ],
          ),
        ],
        if (_feedback case final feedback?)
          Semantics(liveRegion: true, child: Text(feedback)),
        const SizedBox(height: 12),
        FilledButton(
          style: goldLoadingStyle(loading: _busy),
          onPressed: _busy ? null : _load,
          child: ButtonLoadingLabel(
            loading: _busy,
            label: route == null
                ? 'Use Location and Load Directions'
                : 'Reload Directions',
          ),
        ),
      ],
    );
  }
}

String _distance(num meters) => meters >= 1000
    ? '${(meters / 1000).toStringAsFixed(1)} km'
    : '${meters.round()} m';
