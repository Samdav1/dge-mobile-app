import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/button_loading_label.dart';
import '../data/workspace_api.dart';
import 'workspace_ui.dart';
import 'ride_map.dart';

class RideBooking extends ConsumerStatefulWidget {
  const RideBooking({super.key});

  @override
  ConsumerState<RideBooking> createState() => _RideBookingState();
}

typedef _RidePoints = ({LatLng pickup, LatLng destination});

class _RideBookingState extends ConsumerState<RideBooking> {
  static const _labels = [
    'Pickup address',
    'Pickup latitude',
    'Pickup longitude',
    'Destination address',
    'Destination latitude',
    'Destination longitude',
  ];
  final _fields = <String, TextEditingController>{
    for (final label in _labels) label: TextEditingController(),
  };
  bool _busy = false;
  String? _error;
  _RidePoints? _points;
  List<WorkspaceRow> _drivers = const [];
  String? _driver;
  int _step = 0;
  bool _showCoordinates = false;
  bool _placingPickup = true;

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String _text(String label) => _fields[label]!.text.trim();

  LatLng _coordinate(String prefix) {
    final lat = double.tryParse(_text('$prefix latitude'));
    final lng = double.tryParse(_text('$prefix longitude'));
    if (lat == null ||
        lng == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat.abs() > 90 ||
        lng.abs() > 180) {
      throw WorkspaceFailure(
        'Enter valid ${prefix.toLowerCase()} coordinates.',
      );
    }
    return LatLng(lat, lng);
  }

  LatLng? _mapPoint(String label) {
    try {
      return _coordinate(label);
    } on WorkspaceFailure {
      return null;
    }
  }

  void _setPin(LatLng point) {
    if (_busy) return;
    final label = _placingPickup ? 'Pickup' : 'Destination';
    final previous = _mapPoint(label);
    setState(() {
      if (previous != null && previous != point) {
        _fields['$label address']!.clear();
      }
      _fields['$label latitude']!.text = point.latitude.toStringAsFixed(6);
      _fields['$label longitude']!.text = point.longitude.toStringAsFixed(6);
      if (_placingPickup) _placingPickup = false;
      _error = null;
    });
  }

  Future<void> _find() async {
    if (_busy) return;
    try {
      final pickup = _coordinate('Pickup');
      final destination = _coordinate('Destination');
      if (pickup == destination) {
        throw const WorkspaceFailure('Choose a different destination.');
      }
      FocusScope.of(context).unfocus();
      setState(() {
        _busy = true;
        _error = null;
      });
      final rows = await ref
          .read(workspaceApiProvider)
          .list(
            'drivers/nearby',
            query: {'latitude': pickup.latitude, 'longitude': pickup.longitude},
          );
      if (!mounted) return;
      setState(() {
        _points = (pickup: pickup, destination: destination);
        _drivers = rows
            .where(
              (row) =>
                  row['is_online'] == true &&
                  row['is_available'] == true &&
                  row['is_booked'] != true &&
                  field(row, 'driver_id') != null,
            )
            .toList();
        _driver = null;
        _step = 1;
      });
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _request() async {
    final points = _points;
    if (points == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(workspaceApiProvider)
          .write(
            'drivers/trips/request',
            data: {
              'pickup_lat': points.pickup.latitude,
              'pickup_lng': points.pickup.longitude,
              'dropoff_lat': points.destination.latitude,
              'dropoff_lng': points.destination.longitude,
              if (_text('Pickup address').isNotEmpty)
                'pickup_address': _text('Pickup address'),
              if (_text('Destination address').isNotEmpty)
                'dropoff_address': _text('Destination address'),
              'driver_id': ?_driver,
            },
          );
      if (mounted) Navigator.pop(context, true);
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: WorkspaceDrawer(
      title: ['Book Ride', 'Available Drivers', 'Confirm Your Ride'][_step],
      children: [
        if (_step == 0) ...[
          if (RideMap.configured) ...[
            RideMap(
              pickup: _mapPoint('Pickup'),
              destination: _mapPoint('Destination'),
              onTap: _busy ? null : _setPin,
              height: 300,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Pickup pin'),
                  selected: _placingPickup,
                  onSelected: _busy
                      ? null
                      : (_) => setState(() => _placingPickup = true),
                ),
                ChoiceChip(
                  label: const Text('Destination pin'),
                  selected: !_placingPickup,
                  onSelected: _busy
                      ? null
                      : (_) => setState(() => _placingPickup = false),
                ),
              ],
            ),
            Text(
              _placingPickup
                  ? 'Tap the map to place your pickup pin.'
                  : 'Tap the map to place your destination pin.',
            ),
            TextButton.icon(
              onPressed: _busy
                  ? null
                  : () => setState(() => _showCoordinates = !_showCoordinates),
              icon: const Icon(Icons.edit_location_alt_outlined),
              label: Text(
                _showCoordinates ? 'Hide Coordinates' : 'Enter Coordinates',
              ),
            ),
          ],
          for (final label in _labels)
            if (!RideMap.configured ||
                _showCoordinates ||
                label.endsWith('address'))
              TextField(
                enabled: !_busy,
                controller: _fields[label],
                onChanged: label.endsWith('address') || !RideMap.configured
                    ? null
                    : (_) => setState(() {}),

                keyboardType: label.endsWith('address')
                    ? TextInputType.streetAddress
                    : const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                decoration: InputDecoration(labelText: label),
              ),
        ],
        if (_step == 1) ...[
          if (_drivers.isEmpty)
            const Text('No available drivers returned near the pickup.'),
          for (final row in _drivers)
            ListTile(
              leading: const Icon(Icons.local_taxi_outlined),
              title: Text(field(row, 'driver_name') ?? 'Driver'),
              subtitle: Text(
                [
                  field(row, 'car_name'),
                  if (row['distance_km'] case final num distance)
                    '${distance.toStringAsFixed(1)} km away',
                ].nonNulls.join(' · '),
              ),
              selected: _driver == field(row, 'driver_id'),
              onTap: () => setState(() => _driver = field(row, 'driver_id')),
            ),
          TextButton(
            onPressed: () => setState(() => _driver = null),
            child: Text(
              _driver == null
                  ? 'Any available driver selected'
                  : 'Use Any Available Driver',
            ),
          ),
        ],
        if (_points case final route? when _step == 2) ...[
          ListTile(
            title: const Text('Pickup'),
            subtitle: Text(_pointLabel('Pickup', route.pickup)),
          ),
          ListTile(
            title: const Text('Destination'),
            subtitle: Text(_pointLabel('Destination', route.destination)),
          ),
          if (_driver case final id?)
            ListTile(
              title: const Text('Driver'),
              subtitle: Text(
                field(
                      _drivers.firstWhere((row) => row['driver_id'] == id),
                      'driver_name',
                    ) ??
                    'Selected driver',
              ),
            ),
        ],
        if (_error case final error?)
          Semantics(liveRegion: true, child: Text(error)),
        const SizedBox(height: 12),
        FilledButton(
          style: goldLoadingStyle(loading: _busy),
          onPressed: _busy
              ? null
              : switch (_step) {
                  0 => _find,
                  1 => () => setState(() => _step = 2),
                  _ => _request,
                },
          child: ButtonLoadingLabel(
            loading: _busy,
            label: ['Find Drivers', 'Review Ride', 'Request Ride'][_step],
          ),
        ),
        if (_step > 0)
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _step--;
                    _error = null;
                  }),
            child: const Text('Back'),
          ),
      ],
    ),
  );

  String _pointLabel(String name, LatLng point) {
    final address = _text('$name address');
    return address.isEmpty
        ? '${point.latitude.toStringAsFixed(5)}, '
              '${point.longitude.toStringAsFixed(5)}'
        : address;
  }
}
