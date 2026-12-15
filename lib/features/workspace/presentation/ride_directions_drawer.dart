import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_app_bar.dart';
import '../data/google_ride_maps.dart';
import '../data/ride_directions.dart';
import '../data/workspace_api.dart';
import 'ride_map.dart';
import 'workspace_ui.dart';
import 'ride_ui.dart';

const _routePath = String.fromEnvironment('DGE_RIDE_ROUTE_PATH');

final FutureProviderFamily<RideDirections?, (LatLng, LatLng)>
rideDirectionsProvider = FutureProvider.autoDispose
    .family<RideDirections?, (LatLng, LatLng)>((ref, pair) async {
      final maps = ref.watch(ridePlacesProvider);
      final proxy = rideRoutingPath(_routePath);
      final api = proxy == null ? null : ref.watch(workspaceApiProvider);
      if (maps != null) {
        try {
          return await maps.directions(pair.$1, pair.$2);
        } on WorkspaceFailure {
          if (api == null) rethrow;
        }
      }
      if (api == null) return null;
      return await fetchRideDirections(api, _routePath, pair.$1, pair.$2);
    }, retry: (_, _) => null);

class RideDirectionsDrawer extends ConsumerStatefulWidget {
  const RideDirectionsDrawer({
    required this.destination,
    this.showCompletion = false,
    super.key,
  });

  static bool get configured =>
      googleRideServicesConfigured || rideRoutingPath(_routePath) != null;

  final LatLng destination;
  final bool showCompletion;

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
      final maps = ref.read(ridePlacesProvider);
      final route = await (maps == null
          ? fetchRideDirections(api, _routePath, origin, widget.destination)
          : maps.directions(origin, widget.destination));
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
    final maneuver = route.maneuvers.elementAtOrNull(_next);
    if (maneuver == null) {
      setState(() => _position = point);
      return;
    }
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
    final maneuver = route?.maneuvers.elementAtOrNull(_next);
    return RideDrawer(
      title: 'Ride Directions',
      subtitle: route == null
          ? 'Use your current location to get directions to the next stop.'
          : null,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.showCompletion)
            RidePrimaryButton(
              label: 'Review Trip Completion',
              icon: Icons.check,
              onPressed: () => Navigator.pop(context, true),
            ),
          if (widget.showCompletion && route != null)
            TextButton.icon(
              onPressed: _busy ? null : _load,
              icon: const Icon(Icons.refresh),
              label: const Text('Reload Directions'),
            )
          else
            RidePrimaryButton(
              loading: _busy,
              onPressed: _load,
              icon: route == null ? Icons.my_location : Icons.refresh,
              label: route == null ? 'Load Directions' : 'Reload Directions',
            ),
        ],
      ),
      children: [
        if (route != null) ...[
          if (maneuver != null)
            RidePanel(
              highlighted: true,
              child: Row(
                children: [
                  const Icon(
                    Icons.turn_right_outlined,
                    color: dgeGold,
                    size: 28,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (maneuver.meters case final meters?)
                          Text(
                            _distance(meters),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        Text(
                          maneuver.instruction,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          if (RideMap.configured) ...[
            const SizedBox(height: 10),
            RideMap(
              key: ValueKey(route.points),
              destination: widget.destination,
              driver: _position,
              driverLabel: 'Your location',
              route: route.points,
              height: (MediaQuery.sizeOf(context).height * .42).clamp(
                180.0,
                350.0,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (route.meters case final meters?)
                rideBadge(
                  context,
                  Icons.route_outlined,
                  '${_distance(meters)} total',
                ),
              if (route.seconds case final seconds?)
                rideBadge(
                  context,
                  Icons.schedule_outlined,
                  '${rideEta(seconds)} estimated',
                ),
            ],
          ),
          if (route.maneuvers.isNotEmpty)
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
      ],
    );
  }
}

String _distance(num meters) => meters < 1
    ? 'Here'
    : meters >= 1000
    ? rideDistance(meters / 1000)
    : '${meters.round()} m';
