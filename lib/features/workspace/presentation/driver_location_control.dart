import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import '../data/driver_location.dart';
import '../data/ride_tracking.dart';
import '../data/workspace_api.dart';
import 'workspace_ui.dart';

final driverPositionStreamProvider =
    Provider<Future<Stream<Position>> Function()>((ref) => _openPositionStream);

Future<Stream<Position>> _openPositionStream() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw const WorkspaceFailure(
      'Enable Location Services to share your position.',
    );
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission != LocationPermission.whileInUse &&
      permission != LocationPermission.always) {
    throw const WorkspaceFailure(
      'Allow location access to share your position.',
    );
  }
  return Geolocator.getPositionStream(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
  );
}

class DriverLocationControl extends ConsumerStatefulWidget {
  const DriverLocationControl({
    required this.trip,
    required this.viewerId,
    required this.refreshing,
    this.onPosition,
    super.key,
  });

  final WorkspaceRow trip;
  final String? viewerId;
  final bool refreshing;
  final ValueChanged<DriverPosition?>? onPosition;

  @override
  ConsumerState<DriverLocationControl> createState() =>
      _DriverLocationControlState();
}

class _DriverLocationControlState extends ConsumerState<DriverLocationControl>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  static const _cadence = Duration(seconds: 5);
  static const _freshness = Duration(seconds: 15);

  StreamSubscription<Position>? _positions;
  Timer? _timer;
  Position? _latest;
  int _generation = 0;
  bool _starting = false;
  bool _enabled = false;
  bool _inFlight = false;
  bool _foreground = true;
  String? _feedback;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    _foreground =
        binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
    binding.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancel();
    super.dispose();
  }

  void _cancel() {
    _generation++;
    _timer?.cancel();
    _timer = null;
    unawaited(_positions?.cancel());
    _positions = null;
    _latest = null;
    _enabled = false;
    _starting = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) return;
    final wasForeground = _foreground;
    _foreground = state == AppLifecycleState.resumed;
    if (wasForeground && !_foreground && (_enabled || _starting)) {
      setState(() {
        _cancel();
        _feedback =
            'Location sharing stopped when the app went into the background.';
      });
      widget.onPosition?.call(null);
    }
  }

  Future<void> _start(WorkspaceApi api) async {
    if (_starting ||
        _enabled ||
        !_foreground ||
        widget.refreshing ||
        !canShareDriverLocation(widget.trip, widget.viewerId)) {
      return;
    }
    final generation = ++_generation;
    setState(() {
      _starting = true;
      _feedback = null;
    });
    try {
      final confirmed = await workspaceConfirm(
        context,
        'Share location with the rider?',
        'DGE will send your GPS position to the rider.',
      );
      if (!_valid(generation, api) || !confirmed) return;
      final stream = await ref.read(driverPositionStreamProvider)();
      if (!_valid(generation, api)) return;
      void stopped() {
        if (!_valid(generation, api)) return;
        setState(() {
          _cancel();
          _feedback = 'GPS updates stopped. Start sharing again to retry.';
        });
        widget.onPosition?.call(null);
      }

      _positions = stream.listen(
        (position) {
          if (!_valid(generation, api)) return;
          _latest = position;
          final point = readCoordinates(position.latitude, position.longitude);
          if (point != null &&
              position.accuracy >= 0 &&
              position.accuracy <= 70) {
            widget.onPosition?.call((
              point: point,
              updatedAt: position.timestamp,
            ));
          }
        },
        onError: (Object _) => stopped(),
        onDone: stopped,
      );
      _timer = Timer.periodic(
        _cadence,
        (_) => unawaited(_send(generation, api)),
      );
      setState(() {
        _enabled = true;
        _feedback = 'Waiting for a current GPS position.';
      });
    } on WorkspaceFailure catch (error) {
      if (_valid(generation, api)) setState(() => _feedback = error.message);
    } on Exception {
      if (_valid(generation, api)) {
        setState(() => _feedback = 'Could not start location sharing.');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _starting = false);
      }
    }
  }

  bool _valid(int generation, WorkspaceApi api) =>
      mounted &&
      generation == _generation &&
      _foreground &&
      identical(api, ref.read(workspaceApiProvider)) &&
      canShareDriverLocation(widget.trip, widget.viewerId);

  Future<void> _send(int generation, WorkspaceApi api) async {
    if (!_valid(generation, api) ||
        !_enabled ||
        _inFlight ||
        widget.refreshing) {
      return;
    }
    final current = _latest;
    final age = current == null
        ? null
        : DateTime.now().difference(current.timestamp);
    if (current == null ||
        age == null ||
        age.isNegative ||
        age > _freshness ||
        !current.accuracy.isFinite ||
        current.accuracy < 0 ||
        current.accuracy > 70) {
      if (_feedback != 'Waiting for a current GPS position.') {
        setState(() => _feedback = 'Waiting for a current GPS position.');
      }
      return;
    }
    final point = readCoordinates(current.latitude, current.longitude);
    if (point == null) return;
    _inFlight = true;
    try {
      await publishDriverPosition(api, widget.trip, widget.viewerId, point);
      if (_valid(generation, api)) {
        setState(() => _feedback = 'Sharing your location with the rider.');
      }
    } on WorkspaceFailure {
      if (_valid(generation, api)) {
        setState(() => _feedback = 'Could not send your position. Retrying.');
      }
    } finally {
      _inFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen(workspaceApiProvider, (previous, next) {
      if (!identical(previous, next) && (_enabled || _starting)) {
        setState(_cancel);
      }
    });

    return Card(
      child: SwitchListTile(
        title: const Text('Share live location'),
        subtitle: Text(
          _feedback ?? 'Share your position with this ride’s rider.',
        ),
        value: _enabled,
        onChanged: _starting
            ? null
            : (value) {
                if (value) {
                  unawaited(_start(ref.read(workspaceApiProvider)));
                } else {
                  setState(() {
                    _cancel();
                    _feedback = 'Location sharing is off.';
                  });
                  widget.onPosition?.call(null);
                }
              },
      ),
    );
  }
}
