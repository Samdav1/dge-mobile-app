import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/button_loading_label.dart';
import '../data/incoming_ride.dart';
import '../data/ride_tracking.dart';
import '../data/workspace_api.dart';
import 'ride_map.dart';
import 'workspace_ui.dart';

enum IncomingRideResult { accepted, declined, countered }

class IncomingRideDrawer extends ConsumerStatefulWidget {
  const IncomingRideDrawer({required this.request, super.key});

  final WorkspaceRow request;

  @override
  ConsumerState<IncomingRideDrawer> createState() => _IncomingRideDrawerState();
}

class _IncomingRideDrawerState extends ConsumerState<IncomingRideDrawer> {
  final _fare = TextEditingController();
  late final WorkspaceApi _session;
  bool _showCounter = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _session = ref.read(workspaceApiProvider);
  }

  @override
  void dispose() {
    _fare.dispose();
    super.dispose();
  }

  Future<void> _submit(IncomingRideResult result) async {
    final id = field(widget.request, 'id');
    final api = _session;
    if (_busy ||
        id == null ||
        !identical(ref.read(workspaceApiProvider), api)) {
      return;
    }
    final cents = workspaceCents(_fare.text);
    if (result == IncomingRideResult.countered && cents == null) {
      setState(() => _error = 'Enter a valid fare above zero.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (result == IncomingRideResult.declined) {
        final confirmed = await workspaceConfirm(
          context,
          'Decline Ride?',
          'This will cancel the rider’s request.',
        );
        if (!confirmed || !mounted) return;
      }
      await readAssignedRideRequest(api, id);
      if (!mounted || !identical(ref.read(workspaceApiProvider), api)) return;
      final (action, payload) = switch (result) {
        IncomingRideResult.accepted => ('accept', null),
        IncomingRideResult.declined => (
          'cancel',
          {'trip_id': id, 'reason': 'declined'},
        ),
        IncomingRideResult.countered => (
          'counter',
          {'counter_fare': cents! / 100},
        ),
      };
      await api.write(
        'drivers/trips/${Uri.encodeComponent(id)}/$action',
        data: payload,
      );
      if (mounted) Navigator.of(context).pop(result);
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.request;
    final pickup = readCoordinates(row['pickup_lat'], row['pickup_lng']);
    final dropoff = readCoordinates(row['dropoff_lat'], row['dropoff_lng']);
    final fare = row['negotiated_fare'] ?? row['estimated_fare'];
    final distance = row['distance_km'];
    return PopScope(
      canPop: !_busy,
      child: WorkspaceDrawer(
        title: 'Incoming Ride Request',
        children: [
          if (RideMap.configured && pickup != null && dropoff != null)
            RideMap(pickup: pickup, destination: dropoff),
          const SizedBox(height: 8),
          if (field(row, 'rider_name') case final rider?)
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(rider),
            ),
          ListTile(
            leading: const Icon(Icons.location_on_outlined),
            title: const Text('Pickup'),
            subtitle: Text(
              field(row, 'pickup_address') ?? _coordinates(pickup),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.flag_outlined),
            title: const Text('Destination'),
            subtitle: Text(
              field(row, 'dropoff_address') ?? _coordinates(dropoff),
            ),
          ),
          Card(
            child: ListTile(
              title: Text(
                fare is num
                    ? '₦${fare.toStringAsFixed(2)}'
                    : 'Fare unavailable',
              ),
              subtitle: Text(
                row['negotiated_fare'] == null
                    ? 'Estimated fare'
                    : 'Proposed fare',
              ),
              trailing: distance is num
                  ? Text('${distance.toStringAsFixed(1)} km')
                  : null,
            ),
          ),
          if (_showCounter)
            TextField(
              controller: _fare,
              enabled: !_busy,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Counteroffer (NGN)',
              ),
            ),
          if (_error case final error?)
            Semantics(liveRegion: true, child: Text(error)),
          const SizedBox(height: 12),
          FilledButton(
            style: goldLoadingStyle(loading: _busy),
            onPressed: _busy
                ? null
                : () => _submit(
                    _showCounter
                        ? IncomingRideResult.countered
                        : IncomingRideResult.accepted,
                  ),
            child: ButtonLoadingLabel(
              loading: _busy,
              label: _showCounter ? 'Send Counteroffer' : 'Accept Ride',
            ),
          ),
          OutlinedButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _showCounter = !_showCounter;
                    _error = null;
                  }),
            child: Text(_showCounter ? 'Back to Request' : 'Make Counteroffer'),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () => _submit(IncomingRideResult.declined),
            child: const Text('Decline Ride'),
          ),
        ],
      ),
    );
  }

  String _coordinates(LatLng? point) {
    if (point == null) return 'Location unavailable';
    return '${point.latitude.toStringAsFixed(5)}, '
        '${point.longitude.toStringAsFixed(5)}';
  }
}
