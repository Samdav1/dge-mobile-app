import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_app_bar.dart';

import '../data/incoming_ride.dart';
import '../data/ride_tracking.dart';
import '../data/workspace_api.dart';
import 'ride_map.dart';
import 'ride_ui.dart';
import 'workspace_ui.dart';

enum IncomingRideResult { accepted, declined, countered }

class IncomingRideDrawer extends ConsumerStatefulWidget {
  const IncomingRideDrawer({required this.request, super.key});

  final WorkspaceRow request;

  @override
  ConsumerState<IncomingRideDrawer> createState() => _IncomingRideDrawerState();
}

class _IncomingRideDrawerState extends ConsumerState<IncomingRideDrawer> {
  late final WorkspaceApi _session;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _session = ref.read(workspaceApiProvider);
  }

  Future<void> _submit(IncomingRideResult result, {int? cents}) async {
    final id = field(widget.request, 'id');
    final api = _session;
    if (_busy ||
        id == null ||
        !identical(ref.read(workspaceApiProvider), api)) {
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

  Future<void> _counter(num? fare) async {
    final cents = await showRideDrawer<int>(
      context,
      RideFareOffer(initial: fare, isCounter: true),
    );
    if (!mounted || cents == null) return;
    await _submit(IncomingRideResult.countered, cents: cents);
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.request;
    final pickup = readCoordinates(row['pickup_lat'], row['pickup_lng']);
    final dropoff = readCoordinates(row['dropoff_lat'], row['dropoff_lng']);
    final estimate = row['estimated_fare'];
    final proposal = row['negotiated_fare'];
    final proposalCents = proposal is num && proposal > 0
        ? workspaceCents(proposal.toStringAsFixed(2))
        : null;
    final requiresConfirmation = proposalCents != null && proposal != estimate;
    final fare = proposal is num
        ? proposal
        : estimate is num
        ? estimate
        : null;
    final distance = row['distance_km'];
    final name = field(row, 'rider_name');
    final rating = row['rider_rating'];
    final requestedAt = DateTime.tryParse(
      row['requested_at']?.toString() ?? '',
    );
    final expiresAt = DateTime.tryParse(row['expires_at']?.toString() ?? '');
    final deadline = expiresAt ?? requestedAt?.add(const Duration(seconds: 30));
    return PopScope(
      canPop: !_busy,
      child: RideDrawer(
        title: 'Incoming Ride Request',
        subtitle: name == null
            ? 'A passenger is waiting for your response.'
            : rating is num
            ? '$name · ★ ${rating.toStringAsFixed(1)}'
            : name,
        busy: _busy,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RidePrimaryButton(
              // Direct acceptance preserves the system fare. Use the price
              // agreement endpoint when a different amount is proposed.
              onPressed: requiresConfirmation
                  ? () => _submit(
                      IncomingRideResult.countered,
                      cents: proposalCents,
                    )
                  : () => _submit(IncomingRideResult.accepted),
              loading: _busy,
              icon: Icons.check,
              label: requiresConfirmation
                  ? 'Confirm Proposed Fare'
                  : 'Accept Ride',
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : () => _counter(fare),
                    child: const Text(
                      'Counter Offer',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    onPressed: _busy
                        ? null
                        : () => _submit(IncomingRideResult.declined),
                    child: const Text('Decline', textAlign: TextAlign.center),
                  ),
                ),
              ],
            ),
          ],
        ),
        children: [
          if (RideMap.configured && pickup != null && dropoff != null) ...[
            RideMap(pickup: pickup, destination: dropoff, height: 152),
            const SizedBox(height: 12),
          ],
          RideRouteSummary(
            pickup: field(row, 'pickup_address') ?? _coordinates(pickup),
            destination: field(row, 'dropoff_address') ?? _coordinates(dropoff),
          ),
          const SizedBox(height: 10),
          RidePanel(
            highlighted: true,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row['negotiated_fare'] == null
                            ? 'Estimated fare'
                            : 'Proposed fare',
                      ),
                      if (fare != null)
                        Text(
                          rideMoney(fare),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                    ],
                  ),
                ),
                if (distance is num)
                  rideBadge(
                    context,
                    Icons.route_outlined,
                    rideDistance(distance),
                  ),
              ],
            ),
          ),
          if (deadline != null) ...[
            const SizedBox(height: 10),
            _RideRequestCountdown(deadline: deadline),
          ],
          if (requiresConfirmation) ...[
            const SizedBox(height: 8),
            const Text(
              'The passenger must confirm the proposed fare '
              'before you head to pickup.',
            ),
          ],
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(liveRegion: true, child: Text(error)),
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

class _RideRequestCountdown extends StatefulWidget {
  const _RideRequestCountdown({required this.deadline});

  final DateTime deadline;

  @override
  State<_RideRequestCountdown> createState() => _RideRequestCountdownState();
}

class _RideRequestCountdownState extends State<_RideRequestCountdown> {
  late final Timer _timer;
  int get _seconds =>
      (widget.deadline.difference(DateTime.now()).inMilliseconds / 1000)
          .ceil()
          .clamp(0, 30);

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_seconds == 0) timer.cancel();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seconds = _seconds;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Time remaining'),
            Text(seconds > 0 ? '${seconds}s' : 'Checking request…'),
          ],
        ),
        const SizedBox(height: 5),
        LinearProgressIndicator(
          value: seconds / 30,
          minHeight: 3,
          color: dgeGold,
        ),
      ],
    );
  }
}
