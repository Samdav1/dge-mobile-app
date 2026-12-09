import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_app_bar.dart';
import '../data/google_ride_maps.dart';
import '../data/ride_tracking.dart';
import '../data/workspace_api.dart';
import 'ride_history.dart';
import 'ride_map.dart';
import 'ride_ui.dart';
import 'workspace_ui.dart';

final ridePickupProvider = Provider<Future<LatLng> Function()>(
  (_) => _currentPickup,
);

Future<LatLng> _currentPickup() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw const WorkspaceFailure(
      'Turn on Location Services to find your pickup.',
    );
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission != LocationPermission.whileInUse &&
      permission != LocationPermission.always) {
    throw const WorkspaceFailure(
      'Allow location access or choose your pickup on the map.',
    );
  }
  final position = await Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      timeLimit: Duration(seconds: 12),
    ),
  );
  final point = readCoordinates(position.latitude, position.longitude);
  if (point == null) {
    throw const WorkspaceFailure('Pickup location unavailable.');
  }
  return point;
}

final FutureProviderFamily<WorkspaceRow?, String> rideVehicleProvider =
    FutureProvider.autoDispose.family<WorkspaceRow?, String>(
      (ref, id) => ref
          .watch(workspaceApiProvider)
          .readOptional('drivers/${Uri.encodeComponent(id)}/public-profile'),
      retry: (_, _) => null,
    );

String? rideVehicleName(WorkspaceRow? vehicle) {
  final car = field(vehicle, 'car_name');
  final model = field(vehicle, 'car_model');
  if (car == null || car == model) return model ?? car;
  return model == null ? car : '$car $model';
}

class RideBooking extends ConsumerStatefulWidget {
  const RideBooking({this.onBooked, this.header, super.key});

  final VoidCallback? onBooked;
  final Widget Function(VoidCallback onBack)? header;

  @override
  ConsumerState<RideBooking> createState() => _RideBookingState();
}

enum _Stop { pickup, destination }

typedef _Fare = ({num base, num km, num distanceCharge, num total});

class _RideBookingState extends ConsumerState<RideBooking> {
  static const Map<String, (IconData, int, int, int)> _vehicles = {
    'car': (Icons.directions_car_outlined, 500, 300, 1000),
    'van': (Icons.airport_shuttle_outlined, 800, 450, 1500),
    'bike': (Icons.two_wheeler_outlined, 250, 150, 500),
    'truck': (Icons.local_shipping_outlined, 1500, 600, 3000),
    'tricycle': (Icons.electric_rickshaw_outlined, 300, 200, 600),
  };
  final _scroll = ScrollController();
  final _stops = <_Stop, RidePlace>{};
  final _addressRevision = <_Stop, int>{};
  String _vehicle = 'car';
  int? _offerCents;
  bool _busy = false;
  bool _locating = false;
  bool _submitted = false;
  String? _error;
  List<WorkspaceRow> _drivers = const [];
  String? _driver;
  int _step = 0;
  int _visibleDriverCount = 6;
  int _mapRevision = 0;
  _Stop? _mapStop;
  List<LatLng> _route = const [];
  int _routeRevision = 0;

  @override
  void initState() {
    super.initState();
    if (googleRideMapEnabled) unawaited(_useAuthorizedPickup());
  }

  Future<void> _useAuthorizedPickup() async {
    try {
      final permission = await Geolocator.checkPermission();
      if (!mounted || _stops.containsKey(_Stop.pickup)) return;
      if (permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always) {
        await _locatePickup();
      }
    } on Exception {
      // The rider can request a position or choose a place from the form.
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _setStop(_Stop stop, RidePlace place, {bool recenter = false}) {
    final revision = (_addressRevision[stop] ?? 0) + 1;
    _addressRevision[stop] = revision;
    setState(() {
      _stops[stop] = place;
      _mapStop = null;
      _error = null;
      _route = const [];
      if (recenter) _mapRevision++;
    });
    final maps = ref.read(ridePlacesProvider);
    if (maps != null && place.label.isEmpty) {
      unawaited(_labelStop(maps, stop, place.point, revision));
    }
    if (maps != null && _stops.length == 2) unawaited(_loadRoute(maps));
  }

  Future<void> _loadRoute(GoogleRideMaps maps) async {
    final revision = ++_routeRevision;
    try {
      final result = await maps.directions(
        _stops[_Stop.pickup]!.point,
        _stops[_Stop.destination]!.point,
      );
      if (mounted && revision == _routeRevision) {
        setState(() => _route = result.points);
      }
    } on WorkspaceFailure {
      // The selected stops and the backend fare remain available.
    }
  }

  Future<void> _labelStop(
    GoogleRideMaps maps,
    _Stop stop,
    LatLng point,
    int revision,
  ) async {
    try {
      final label = await maps.address(point);
      if (mounted && label != null && _addressRevision[stop] == revision) {
        setState(() => _stops[stop] = (point: point, label: label));
      }
    } on WorkspaceFailure {
      // A picked pin can still be booked with its GPS coordinates.
    }
  }

  Future<void> _locatePickup() async {
    if (_locating || _busy) return;
    final revision = _addressRevision[_Stop.pickup];
    setState(() {
      _locating = true;
      _error = null;
    });
    try {
      final point = await ref.read(ridePickupProvider)();
      if (mounted && _addressRevision[_Stop.pickup] == revision) {
        _setStop(_Stop.pickup, (point: point, label: ''), recenter: true);
      }
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Could not find your current location.');
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _chooseStop(_Stop stop) async {
    final maps = ref.read(ridePlacesProvider);
    if (maps == null) {
      if (RideMap.configured) {
        setState(() => _mapStop = stop);
        _scrollToMap();
      } else {
        setState(() => _error = 'Map search is unavailable on this build.');
      }
      return;
    }
    final result = await showRideDrawer<({RidePlace? place, bool onMap})>(
      context,
      _ChooseRidePlace(
        maps: maps,
        stop: stop,
        near: _stops[_Stop.pickup]?.point,
      ),
    );
    if (!mounted || result == null) return;
    if (result.place case final place?) {
      _setStop(stop, place, recenter: true);
    } else if (result.onMap) {
      setState(() => _mapStop = stop);
      _scrollToMap();
    }
  }

  void _scrollToMap() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _changeStep(int step) {
    _scrollToMap();
    setState(() {
      _step = step;
      _error = null;
      _mapStop = null;
    });
  }

  void _back() {
    if (_busy) return;
    if (_step > 0) {
      _changeStep(_step - 1);
    } else if (_mapStop != null) {
      setState(() => _mapStop = null);
    } else {
      Navigator.maybePop(context);
    }
  }

  Future<void> _paymentMethod() => showRideDrawer<void>(
    context,
    RideDrawer(
      title: 'Payment Method',
      children: [
        RidePanel(
          child: Builder(
            builder: (context) => ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.account_balance_wallet_outlined,
                color: dgeGold,
              ),
              title: const Text('DGE Wallet'),
              trailing: const Icon(Icons.check_circle, color: dgeGold),
              onTap: () => Navigator.pop(context),
            ),
          ),
        ),
        const ListTile(
          enabled: false,
          leading: Icon(Icons.payments_outlined),
          title: Text('Cash'),
          subtitle: Text('Unavailable for this ride'),
        ),
      ],
    ),
  );

  Future<void> _find() async {
    final pickup = _stops[_Stop.pickup]?.point;
    final destination = _stops[_Stop.destination]?.point;
    if (_busy) return;
    if (pickup == null || destination == null || pickup == destination) {
      setState(
        () => _error = pickup == destination && pickup != null
            ? 'Choose a different destination.'
            : 'Choose a pickup and destination.',
      );
      return;
    }
    final api = ref.read(workspaceApiProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final rows = await api.list(
        'drivers/nearby',
        query: {
          'latitude': pickup.latitude,
          'longitude': pickup.longitude,
          'include_all': false,
          'radius': 5,
        },
      );
      if (!mounted || !identical(api, ref.read(workspaceApiProvider))) return;
      _drivers =
          rows
              .where(
                (row) =>
                    row['is_online'] == true &&
                    row['is_available'] == true &&
                    row['is_booked'] != true &&
                    field(row, 'driver_id') != null,
              )
              .toList()
            ..sort((a, b) => _driverDistance(a).compareTo(_driverDistance(b)));
      _driver = null;
      _visibleDriverCount = 6;
      _offerCents = null;
      _changeStep(1);
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _request() async {
    if (_busy || _submitted) return;
    final pickup = _stops[_Stop.pickup]!;
    final destination = _stops[_Stop.destination]!;
    final api = ref.read(workspaceApiProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await api.write(
        'drivers/trips/request',
        data: {
          'pickup_lat': pickup.point.latitude,
          'pickup_lng': pickup.point.longitude,
          'dropoff_lat': destination.point.latitude,
          'dropoff_lng': destination.point.longitude,
          if (pickup.label.isNotEmpty) 'pickup_address': pickup.label,
          if (destination.label.isNotEmpty)
            'dropoff_address': destination.label,
          'driver_id': ?_driver,
          if (_vehicle != 'car') 'vehicle_type': _vehicle,
          if (_offerCents case final amount?) 'negotiated_fare': amount / 100,
        },
      );
      if (!mounted || !identical(api, ref.read(workspaceApiProvider))) return;
      if (widget.onBooked case final callback?) {
        setState(() => _submitted = true);
        callback();
      } else {
        Navigator.pop(context, true);
      }
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static num _driverDistance(WorkspaceRow row) => switch (row['distance_km']) {
    final num value when value.isFinite && value >= 0 => value,
    _ => double.infinity,
  };

  bool _supportsVehicle(WorkspaceRow row) {
    final types = row['supported_vehicles'];
    if (types is! List || types.isEmpty) return _vehicle == 'car';
    return types.whereType<String>().any(
      (type) => type.toLowerCase() == _vehicle,
    );
  }

  String _stopLabel(_Stop stop) {
    final place = _stops[stop];
    if (place == null) {
      return stop == _Stop.pickup ? 'Choose pickup' : 'Where to?';
    }
    if (place.label.isNotEmpty) return place.label;
    return stop == _Stop.pickup
        ? 'Pickup pin selected'
        : 'Destination pin selected';
  }

  Widget _vehiclePicker() => SizedBox(
    height: 49,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        for (final entry in _vehicles.entries)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: ChoiceChip(
              showCheckmark: false,
              avatar: Icon(
                entry.value.$1,
                size: 18,
                color: _vehicle == entry.key ? Colors.white : dgeGold,
              ),
              label: Text(workspaceStatus(entry.key)),
              labelStyle: _vehicle == entry.key
                  ? const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    )
                  : null,
              selectedColor: dgeGold,
              selected: _vehicle == entry.key,
              onSelected: _busy
                  ? null
                  : (_) => setState(() {
                      _vehicle = entry.key;
                      _driver = null;
                      _offerCents = null;
                    }),
              shape: const StadiumBorder(),
            ),
          ),
      ],
    ),
  );

  Widget _driverTile(WorkspaceRow driver, {required bool selectable}) {
    final id = field(driver, 'driver_id');
    final vehicle = id == null || field(driver, 'plate_number') != null
        ? null
        : ref.watch(rideVehicleProvider(id)).value;
    final name = field(driver, 'driver_name') ?? 'Driver';
    final distance = _driverDistance(driver);
    final selected = id == _driver;
    final rating = driver['rating'];
    final assignedPlate = field(driver, 'plate_number');
    final registeredPlate = field(vehicle, 'plate_number');
    final plate =
        assignedPlate ??
        (registeredPlate == null ? null : 'Registered plate $registeredPlate');
    final color =
        field(driver, 'car_color') ??
        field(driver, 'vehicle_color') ??
        field(vehicle, 'car_color') ??
        field(vehicle, 'vehicle_color');
    return RidePanel(
      highlighted: selected,
      padding: EdgeInsets.zero,
      child: ListTile(
        onTap: selectable && !_busy ? () => setState(() => _driver = id) : null,
        leading: CircleAvatar(
          backgroundColor: dgeGold.withValues(alpha: .16),
          foregroundColor: dgeGold,
          child: Text(name.characters.first.toUpperCase()),
        ),
        title: Text(name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              field(driver, 'car_name') ??
                  rideVehicleName(vehicle) ??
                  'Available driver',
            ),
            if (plate != null || color != null)
              Text([plate, color].nonNulls.join(' · ')),
            Text(
              [
                if (distance < .1)
                  'Near pickup'
                else if (distance.isFinite)
                  '${rideDistance(distance)} from pickup',
                if (rating is num) '★ ${rating.toStringAsFixed(1)}',
              ].join(' · '),
            ),
          ],
        ),
        trailing: selectable
            ? Icon(
                selected ? Icons.check_circle : Icons.radio_button_unchecked,
                color: dgeGold,
                size: 20,
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = _drivers
        .where((row) => field(row, 'driver_id') == _driver)
        .firstOrNull;
    final matching = _drivers.where(_supportsVehicle).toList();
    final pickup = _stops[_Stop.pickup]?.point;
    final destination = _stops[_Stop.destination]?.point;
    final theme = Theme.of(context).textTheme;
    final top = widget.header?.call(_back);
    final pickupIcon = _locating
        ? const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.my_location, color: dgeGold);
    final reviewFare = _step == 2 && pickup != null && destination != null
        ? _estimate(pickup, destination)
        : null;
    return PopScope(
      canPop: !_busy && _step == 0 && _mapStop == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy && (_step > 0 || _mapStop != null)) _back();
      },
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  controller: _scroll,
                  padding: EdgeInsets.zero,
                  children: [
                    Stack(
                      children: [
                        if (RideMap.configured)
                          RideMap(
                            key: ValueKey((_step, _mapRevision, _driver)),
                            height:
                                (MediaQuery.sizeOf(context).height *
                                        (_step == 0 ? .34 : .24))
                                    .clamp(155.0, 310.0),
                            pickup: pickup,
                            destination: destination,
                            route: _route,
                            driver: selected == null
                                ? null
                                : _driverPoint(selected),
                            nearbyDrivers: _step == 1
                                ? matching
                                      .map(_driverPoint)
                                      .nonNulls
                                      .take(12)
                                      .toList()
                                : const [],
                            onTap: _mapStop == null
                                ? null
                                : (point) => _setStop(_mapStop!, (
                                    point: point,
                                    label: '',
                                  )),
                          )
                        else
                          SizedBox(height: top == null ? 0 : 62),
                        if (top != null)
                          PositionedDirectional(
                            top: 4,
                            start: 16,
                            end: 16,
                            child: top,
                          ),
                        if (_mapStop case final stop?)
                          PositionedDirectional(
                            start: 16,
                            end: 16,
                            bottom: 42,
                            child: IgnorePointer(
                              child: Center(
                                child: rideBadge(
                                  context,
                                  Icons.location_on_outlined,
                                  stop == _Stop.pickup
                                      ? 'Tap the map to set pickup'
                                      : 'Tap the map to set destination',
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  [
                                    'Request a Ride',
                                    'System Drivers',
                                    'Confirm Your Ride',
                                  ][_step],
                                  style: theme.headlineSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (_step == 0)
                                IconButton(
                                  onPressed: _busy
                                      ? null
                                      : () => workspaceDrawer<void>(
                                          context,
                                          const RideHistory(),
                                        ),
                                  tooltip: 'Trip History',
                                  icon: const Icon(Icons.history),
                                ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            [
                              'Set your pickup and destination.',
                              '${matching.length} available · Closest first',
                              'Review your route and fare.',
                            ][_step],
                          ),
                          const SizedBox(height: 14),
                          if (_step == 0) ...[
                            RidePanel(
                              padding: EdgeInsets.zero,
                              child: Column(
                                children: [
                                  for (final stop in _Stop.values)
                                    ListTile(
                                      leading: Icon(
                                        stop == _Stop.pickup
                                            ? Icons.trip_origin
                                            : Icons.location_on_outlined,
                                        color: dgeGold,
                                      ),
                                      title: Text(
                                        _stopLabel(stop),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      onTap: _busy
                                          ? null
                                          : () => _chooseStop(stop),
                                      trailing: stop == _Stop.pickup
                                          ? IconButton(
                                              tooltip: 'Use current location',
                                              onPressed: _locating || _busy
                                                  ? null
                                                  : _locatePickup,
                                              icon: pickupIcon,
                                            )
                                          : const Icon(Icons.chevron_right),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text('Vehicle type', style: theme.titleSmall),
                            _vehiclePicker(),
                          ],
                          if (_step == 1) ...[
                            if (matching.isEmpty)
                              const RidePanel(
                                child: Text(
                                  'No nearby drivers are available '
                                  'for this vehicle.',
                                ),
                              ),
                            for (final driver in matching.take(
                              _visibleDriverCount,
                            ))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _driverTile(driver, selectable: true),
                              ),
                            if (matching.length > _visibleDriverCount)
                              TextButton(
                                onPressed: () =>
                                    setState(() => _visibleDriverCount += 6),
                                child: const Text('Show more drivers'),
                              ),
                            if (_driver != null)
                              TextButton(
                                onPressed: () => setState(() => _driver = null),
                                child: const Text('Use any available driver'),
                              ),
                          ],
                          if (reviewFare != null) ...[
                            if (selected != null)
                              _driverTile(selected, selectable: false)
                            else
                              const RidePanel(
                                child: Text('Any available driver'),
                              ),
                            const SizedBox(height: 10),
                            RideRouteSummary(
                              pickup: _stopLabel(_Stop.pickup),
                              destination: _stopLabel(_Stop.destination),
                            ),
                            const SizedBox(height: 10),
                            _fareSummary(reviewFare),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error case final error?)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          error,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    if (_step == 0)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.account_balance_wallet_outlined,
                          color: dgeGold,
                        ),
                        title: const Text('Payment method'),
                        onTap: _busy ? null : _paymentMethod,
                        trailing: rideBadge(context, Icons.check, 'DGE Wallet'),
                      ),
                    Row(
                      children: [
                        if (reviewFare != null) ...[
                          Expanded(
                            child: FilledButton.tonal(
                              style: FilledButton.styleFrom(
                                backgroundColor: rideNeutral(context),
                                foregroundColor: Theme.of(context)
                                    .colorScheme
                                    .onSurface,
                                minimumSize: const Size(0, 48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: _busy
                                  ? null
                                  : () => _negotiate(reviewFare.total),
                              child: Text(
                                _offerCents == null
                                    ? 'Negotiate'
                                    : 'Edit Offer',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: RidePrimaryButton(
                            label: [
                              'See Available Drivers',
                              'Review Ride',
                              'Book Ride',
                            ][_step],
                            icon: Icons.arrow_forward,
                            loading: _busy || _submitted,
                            onPressed: switch (_step) {
                              0 => _find,
                              1 when matching.isNotEmpty => () => _changeStep(
                                2,
                              ),
                              2 => _request,
                              _ => null,
                            },
                          ),
                        ),
                      ],
                    ),
                    if (top == null && _step > 0)
                      TextButton(
                        onPressed: _busy ? null : _back,
                        child: const Text('Back'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  LatLng? _driverPoint(WorkspaceRow driver) =>
      readCoordinates(driver['latitude'], driver['longitude']);

  _Fare _estimate(LatLng pickup, LatLng destination) {
    final (_, base, rate, minimum) = _vehicles[_vehicle]!;
    // Match the backend's standard tariff and straight-line distance estimate.
    final meters = Distance.withRadius(
      6371000,
      roundResult: false,
      calculator: const Haversine(),
    ).as(LengthUnit.Meter, pickup, destination);
    final km = (meters / 1000 * 10000).round() / 10000;
    final distanceCharge = km * rate;
    return (
      base: base,
      km: km,
      distanceCharge: distanceCharge,
      total: (base + distanceCharge).clamp(minimum, double.infinity),
    );
  }

  Widget _fareSummary(_Fare fare) {
    final (:base, :km, :distanceCharge, total: estimate) = fare;
    final subtotal = base + distanceCharge;
    return RidePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Fare Details', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final (label, value) in [
            ('Base fare', base),
            ('Distance charge · ${rideDistance(km)}', distanceCharge),
            if (estimate > subtotal)
              ('Minimum fare adjustment', estimate - subtotal),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(child: Text(label)),
                  Text(rideMoney(value)),
                ],
              ),
            ),
          const Divider(),
          Row(
            children: [
              Expanded(
                child: Text(
                  _offerCents == null
                      ? 'Total fare estimate'
                      : 'Proposed total fare',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              Text(
                rideMoney(_offerCents == null ? estimate : _offerCents! / 100),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _negotiate(num estimate) async {
    final result = await showRideDrawer<int>(
      context,
      RideFareOffer(initial: estimate, currentCents: _offerCents),
    );
    if (mounted && result != null) {
      setState(() => _offerCents = result == 0 ? null : result);
    }
  }
}

class _ChooseRidePlace extends StatefulWidget {
  const _ChooseRidePlace({required this.maps, required this.stop, this.near});

  final GoogleRideMaps maps;
  final _Stop stop;
  final LatLng? near;

  @override
  State<_ChooseRidePlace> createState() => _ChooseRidePlaceState();
}

class _ChooseRidePlaceState extends State<_ChooseRidePlace> {
  final String _session = ridePlaceSession();
  Timer? _debounce;
  int _generation = 0;
  bool _selecting = false;
  bool _searching = false;
  String? _status;
  List<RidePrediction> _results = const [];

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _search(String input) {
    _debounce?.cancel();
    final generation = ++_generation;
    final query = input.trim();
    setState(() {
      _searching = query.length >= 3;
      _results = const [];
      _status = null;
    });
    if (!_searching) return;
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final results = await widget.maps.search(
          query,
          _session,
          near: widget.near,
        );
        if (!mounted || generation != _generation) return;
        setState(() {
          _results = results;
          _status = results.isEmpty ? 'No matching places.' : null;
          _searching = false;
        });
      } on WorkspaceFailure catch (error) {
        if (!mounted || generation != _generation) return;
        setState(() {
          _status = error.message;
          _searching = false;
        });
      }
    });
  }

  Future<void> _choose(RidePrediction item) async {
    if (_selecting) return;
    setState(() => _selecting = true);
    try {
      final place = await widget.maps.place(item, _session);
      if (mounted) Navigator.pop(context, (place: place, onMap: false));
    } on WorkspaceFailure catch (error) {
      if (mounted) {
        setState(() {
          _status = error.message;
          _selecting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => RideDrawer(
    title: widget.stop == _Stop.pickup ? 'Choose Pickup' : 'Choose Destination',
    busy: _selecting,
    footer: TextButton.icon(
      onPressed: _selecting
          ? null
          : () => Navigator.pop(context, (place: null, onMap: true)),
      icon: const Icon(Icons.location_on_outlined),
      label: const Text('Set pin on map'),
    ),
    children: [
      TextField(
        autofocus: true,
        enabled: !_selecting,
        onChanged: _search,
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.search),
          hintText: 'Search a place or address',
        ),
      ),
      if (_searching || _selecting) const LinearProgressIndicator(minHeight: 2),
      if (_status case final status?)
        Padding(
          padding: const EdgeInsets.all(8),
          child: Semantics(liveRegion: true, child: Text(status)),
        ),
      for (final result in _results)
        ListTile(
          enabled: !_selecting,
          leading: const Icon(Icons.location_on_outlined, color: dgeGold),
          title: Text(result.label),
          onTap: () => _choose(result),
        ),
      const Padding(
        padding: EdgeInsets.all(8),
        child: Text('Google Maps', textAlign: TextAlign.end),
      ),
    ],
  );
}
