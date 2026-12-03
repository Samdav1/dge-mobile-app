import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/workspace_api.dart';
import '../data/ride_tracking.dart';
import '../data/ride_socket.dart';
import '../../auth/presentation/auth_controller.dart';
import 'ride_map.dart';
import 'ride_directions_drawer.dart';
import 'driver_location_control.dart';
import '../data/driver_location.dart';
import '../data/incoming_ride.dart';
import 'incoming_ride_drawer.dart';
import 'workspace_ui.dart';
import 'ride_booking.dart';
import 'ride_history.dart';

final FutureProvider<
  ({WorkspaceRow? trip, String? user, DriverPosition? driver})
>
_activeTrip =
    FutureProvider.autoDispose<
      ({WorkspaceRow? trip, String? user, DriverPosition? driver})
    >((ref) async {
      final api = ref.watch(workspaceApiProvider);
      final trip = await api.readOptional('drivers/trips/active');
      final user = trip == null
          ? null
          : field(await api.read('users/me'), 'id');
      DriverPosition? driver;
      if (trip != null) {
        try {
          driver = await readAssignedDriverPosition(api, trip, user);
        } on WorkspaceFailure {
          // Missing location data must not block trip details.
        }
      }
      if (ref.mounted && trip != null) {
        final timer = Timer(const Duration(seconds: 12), ref.invalidateSelf);
        ref.onDispose(timer.cancel);
      }
      return (trip: trip, user: user, driver: driver);
    }, retry: (_, _) => null);

const _rideActions = {
  'accept': 'Accept Ride',
  'accept_counter': 'Accept Counteroffer',
  'arrive': 'Mark Arrival',
  'start': 'Start Trip',
  'confirm_start': 'Confirm Pickup',
  'complete': 'Complete Ride',
  'cancel': 'Cancel Ride',
};

final StreamProvider<RideSocketEvent> _rideSocket =
    StreamProvider.autoDispose<RideSocketEvent>((ref) {
      final token = ref.watch(
        authControllerProvider.select((state) => state.session?.accessToken),
      );
      if (token == null) return const Stream.empty();
      final uri = rideSocketUri(
        ref.watch(workspaceApiProvider).apiBaseUrl,
        token,
        websocketBase: const String.fromEnvironment('DGE_WS_BASE_URL'),
      );
      return uri == null ? const Stream.empty() : watchRideSocket(uri);
    }, retry: (_, _) => null);

class RidesPage extends ConsumerStatefulWidget {
  const RidesPage({super.key});

  @override
  ConsumerState<RidesPage> createState() => _RidesPageState();
}

class _RidesPageState extends ConsumerState<RidesPage> {
  ({
    String tripId,
    String? driverId,
    String? viewerId,
    DriverPosition position,
  })?
  _live;

  RideSocketEvent? _counter;
  String? _counterSession;
  bool _acceptingCounter = false;

  Future<void> _acceptCounter(RideSocketEvent offer) async {
    if (_acceptingCounter) return;
    final id = offer.tripId!;
    final token = _counterSession;
    final confirmed = await workspaceConfirm(
      context,
      'Accept Counteroffer',
      'Accept the proposed fare of ₦${offer.counterFare!.toStringAsFixed(2)}?',
    );
    if (!mounted ||
        !confirmed ||
        _acceptingCounter ||
        _counter != offer ||
        token == null ||
        token != ref.read(authControllerProvider).session?.accessToken) {
      return;
    }
    final active = ref.read(_activeTrip).value;
    if (field(active?.trip, 'id') != id ||
        field(active?.trip, 'status') != 'pending' ||
        active?.user == null ||
        active?.user != field(active?.trip, 'rider_id')) {
      return;
    }

    setState(() => _acceptingCounter = true);
    try {
      await ref
          .read(workspaceApiProvider)
          .write('drivers/trips/${Uri.encodeComponent(id)}/accept_counter');
      if (mounted && _counter == offer) setState(() => _counter = null);
    } on WorkspaceFailure catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) {
        setState(() => _acceptingCounter = false);
        ref.invalidate(_activeTrip);
      }
    }
  }

  WorkspaceRow? _incoming;
  WorkspaceApi? _incomingSession;
  final _loadingIncoming = <String>{};
  int _incomingGeneration = 0;

  Future<void> _readIncoming(String id) async {
    if (!_loadingIncoming.add(id)) return;
    final api = ref.read(workspaceApiProvider);
    final generation = ++_incomingGeneration;
    try {
      final request = await readAssignedRideRequest(api, id);
      if (!mounted ||
          generation != _incomingGeneration ||
          !identical(ref.read(workspaceApiProvider), api)) {
        return;
      }
      setState(() {
        _incoming = request;
        _incomingSession = api;
      });
      ref.invalidate(_activeTrip);
    } on WorkspaceFailure {
      // Ignore sockets for requests this account cannot act on.
    } finally {
      _loadingIncoming.remove(id);
    }
  }

  Future<void> _reviewIncoming(WorkspaceRow request) async {
    final result = await workspaceDrawer<IncomingRideResult>(
      context,
      IncomingRideDrawer(request: request),
    );
    if (!mounted || result == null) return;
    if (result != IncomingRideResult.countered &&
        field(_incoming, 'id') == field(request, 'id')) {
      setState(() => _incoming = null);
    }
    final message = switch (result) {
      IncomingRideResult.accepted => 'Ride accepted. Head to the pickup.',
      IncomingRideResult.declined => 'Ride declined.',
      IncomingRideResult.countered => 'Counteroffer sent.',
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    ref.invalidate(_activeTrip);
  }

  void _onSocketEvent(RideSocketEvent event) {
    final active = ref.read(_activeTrip).value;
    final trip = active?.trip;
    final id = field(trip, 'id');
    if (event.type == 'ride_request') {
      final requestId = event.tripId;
      if (requestId != null && (id == null || id == requestId)) {
        unawaited(_readIncoming(requestId));
      }
      return;
    }
    if (const {
      'ride_accepted',
      'ride_cancelled',
      'ride_request_timeout',
      'ride_completed',
    }.contains(event.type)) {
      if (_loadingIncoming.contains(event.tripId)) _incomingGeneration++;
      if (event.tripId != null && event.tripId == field(_incoming, 'id')) {
        setState(() => _incoming = null);
      }
    }
    if (event.counterFare != null) {
      if (id != null && event.tripId != id) return;
      setState(() {
        _counter = event;
        _counterSession = ref.read(authControllerProvider).session?.accessToken;
      });
      if (id == null) ref.invalidate(_activeTrip);
      return;
    }
    if (_counter != null &&
        event.tripId == _counter?.tripId &&
        const {
          'ride_accepted',
          'ride_cancelled',
          'ride_request_timeout',
          'ride_completed',
        }.contains(event.type)) {
      setState(() => _counter = null);
    }
    if (event.position == null) {
      if ((id != null && (event.tripId == null || event.tripId == id)) ||
          (id == null && event.type == 'ride_accepted')) {
        ref.invalidate(_activeTrip);
      }
      return;
    }
    if (trip == null || id == null) return;
    final position = positionForRide(event, trip, active?.user);
    if (position == null) return;
    final driverId = field(trip, 'driver_id');
    setState(
      () => _live = (
        tripId: id,
        driverId: driverId,
        viewerId: active?.user,
        position: position,
      ),
    );
  }

  Future<void> _book(BuildContext context, WidgetRef ref) async {
    final saved = await workspaceDrawer<bool>(context, const RideBooking());
    if (context.mounted && saved == true) ref.invalidate(_activeTrip);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(_rideSocket, (_, state) {
      if (state case AsyncData(:final value)) _onSocketEvent(value);
    });
    final activeTrip = ref.watch(_activeTrip);
    return WorkspacePage(
      title: 'DGE Rides',
      body: activeTrip.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) =>
            WorkspaceError(error, () => ref.invalidate(_activeTrip)),
        data: (result) {
          final trip = result.trip;
          final status = field(trip, 'status');
          final id = field(trip, 'id');
          final isRider =
              result.user != null && result.user == field(trip, 'rider_id');
          final isDriver =
              result.user != null &&
              result.user == field(trip, 'driver_user_id');
          final live = _live;
          final useLive =
              isRider &&
              tracksAssignedDriver(status) &&
              live != null &&
              live.tripId == id &&
              live.driverId == field(trip, 'driver_id') &&
              live.viewerId == result.user &&
              (result.driver == null ||
                  live.position.updatedAt.isAfter(result.driver!.updatedAt));
          final offer = _counter;
          final showOffer =
              isRider &&
              id != null &&
              offer?.tripId == id &&
              status == 'pending' &&
              _counterSession != null &&
              _counterSession ==
                  ref.watch(
                    authControllerProvider.select(
                      (state) => state.session?.accessToken,
                    ),
                  );
          final incoming = _incoming;
          final showIncoming =
              incoming != null &&
              identical(ref.watch(workspaceApiProvider), _incomingSession) &&
              (trip == null ||
                  (id == field(incoming, 'id') && status == 'pending'));
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Icon(
                Icons.local_taxi_outlined,
                size: 52,
                color: Theme.of(context).colorScheme.primary,
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () =>
                      workspaceDrawer<void>(context, const RideHistory()),
                  icon: const Icon(Icons.history),
                  label: const Text('Trip History'),
                ),
              ),
              if (showIncoming)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.notifications_active_outlined),
                    title: const Text('Incoming Ride Request'),
                    subtitle: Text(
                      field(incoming, 'pickup_address') ??
                          'Review pickup and fare',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _reviewIncoming(incoming),
                  ),
                ),
              if (trip == null) ...[
                const ListTile(
                  title: Text('No active ride'),
                  subtitle: Text('Enter pickup and destination coordinates.'),
                ),
                FilledButton(
                  onPressed: () => _book(context, ref),
                  child: const Text('Book Ride'),
                ),
              ] else ...[
                _ActiveRideLocation(
                  trip: trip,
                  stageTitle: _stageTitle(status, isDriver: isDriver),
                  driver: useLive ? live.position : result.driver,
                  showDriverPosition: isRider,
                  canNavigate:
                      isDriver &&
                      const {
                        'active',
                        'en_route',
                        'arrived',
                        'awaiting_confirmation',
                        'in_progress',
                      }.contains(status),
                ),
                if (canShareDriverLocation(trip, result.user))
                  DriverLocationControl(
                    key: ValueKey((id, result.user)),
                    trip: trip,
                    viewerId: result.user,
                    refreshing: activeTrip.isLoading,
                  ),
                const SizedBox(height: 8),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.local_taxi_outlined),
                    title: Text(_stageTitle(status, isDriver: isDriver)),
                    subtitle: const Text('View trip details'),
                    trailing: const Icon(Icons.expand_less),
                    onTap: id == null
                        ? null
                        : () => workspaceDrawer<void>(
                            context,
                            _RideStageDrawer(tripId: id),
                          ),
                  ),
                ),
                if (showOffer && offer != null)
                  Card(
                    child: ListTile(
                      title: const Text('Driver Counteroffer'),
                      subtitle: Text(
                        '₦${offer.counterFare!.toStringAsFixed(2)}',
                      ),
                      trailing: FilledButton(
                        onPressed: _acceptingCounter
                            ? null
                            : () => _acceptCounter(offer),
                        child: const Text('Review'),
                      ),
                    ),
                  ),
                if (isDriver && status == 'pending' && !showIncoming)
                  FilledButton(
                    onPressed: () => _reviewIncoming(trip),
                    child: const Text('Review Ride Request'),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

String _stageTitle(String? status, {required bool isDriver}) =>
    switch (status) {
      'pending' => isDriver ? 'Ride Requested' : 'Waiting for Driver',
      'active' => 'Ride Accepted',
      'en_route' => 'Driver En Route',
      'arrived' => isDriver ? 'Waiting for Passenger' : 'Driver at Pickup',
      'awaiting_confirmation' =>
        isDriver ? 'Waiting for Pickup Confirmation' : 'Confirm Your Pickup',
      'in_progress' => 'Trip in Progress',
      _ => workspaceStatus(status),
    };

class _RideStageDrawer extends ConsumerStatefulWidget {
  const _RideStageDrawer({required this.tripId});

  final String tripId;

  @override
  ConsumerState<_RideStageDrawer> createState() => _RideStageDrawerState();
}

class _RideStageDrawerState extends ConsumerState<_RideStageDrawer> {
  bool _busy = false;
  String? _error;

  Future<void> _action(String action, String? status) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final confirmed = await workspaceConfirm(
        context,
        _rideActions[action]!,
        'Update this ride?',
      );
      if (!mounted || !confirmed || ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final active = ref.read(_activeTrip);
      if (active.hasError ||
          field(active.value?.trip, 'id') != widget.tripId ||
          field(active.value?.trip, 'status') != status) {
        setState(
          () => _error = 'The ride status changed. Review it and retry.',
        );
        return;
      }
      await ref
          .read(workspaceApiProvider)
          .write('drivers/trips/${Uri.encodeComponent(widget.tripId)}/$action');
      if (mounted) ref.invalidate(_activeTrip);
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = ref.watch(_activeTrip);
    final result = active.value;
    final trip = result?.trip;
    if (active.hasError || field(trip, 'id') != widget.tripId) {
      return WorkspaceDrawer(
        title: 'Ride Details',
        children: [
          if (active.isLoading)
            const LinearProgressIndicator()
          else if (active.hasError)
            WorkspaceError(active.error!, () => ref.invalidate(_activeTrip))
          else
            const Text(
              'This ride is no longer active. View it in Trip History.',
            ),
        ],
      );
    }
    final viewer = result?.user;
    final isDriver = viewer != null && viewer == field(trip, 'driver_user_id');
    final isRider = viewer != null && viewer == field(trip, 'rider_id');
    final status = field(trip, 'status');
    final action = switch (status) {
      'active' || 'en_route' when isDriver => 'arrive',
      'arrived' when isDriver => 'start',
      'awaiting_confirmation' when isRider => 'confirm_start',
      'in_progress' when isDriver => 'complete',
      _ => null,
    };
    final canCancel =
        (isRider || isDriver) && (status == 'pending' || status == 'active');
    final agreedFare = trip?['negotiated_fare'];
    final fare = trip?['final_fare'] ?? agreedFare ?? trip?['estimated_fare'];
    return WorkspaceDrawer(
      title: _stageTitle(status, isDriver: isDriver),
      children: [
        if (_busy) const LinearProgressIndicator(),
        if (_error case final error?)
          Semantics(liveRegion: true, child: Text(error)),
        if (field(trip, isDriver ? 'rider_name' : 'driver_name')
            case final name?)
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person_outline)),
            title: Text(name),
            subtitle: Text(isDriver ? 'Passenger' : 'Assigned driver'),
          ),
        ListTile(
          leading: const Icon(Icons.trip_origin),
          title: const Text('Pickup'),
          subtitle: Text(
            field(trip, 'pickup_address') ?? 'Pinned pickup location',
          ),
        ),
        ListTile(
          leading: const Icon(Icons.place_outlined),
          title: const Text('Destination'),
          subtitle: Text(
            field(trip, 'dropoff_address') ?? 'Pinned destination',
          ),
        ),
        if (fare is num)
          ListTile(
            leading: const Icon(Icons.payments_outlined),
            title: Text('₦${fare.toStringAsFixed(2)}'),
            subtitle: Text(
              trip?['final_fare'] != null
                  ? 'Final fare'
                  : agreedFare != null
                  ? 'Agreed fare'
                  : 'Estimated fare',
            ),
          ),
        if (action != null)
          FilledButton(
            onPressed: _busy ? null : () => _action(action, status),
            child: Text(_rideActions[action]!),
          ),
        if (canCancel)
          OutlinedButton(
            onPressed: _busy ? null : () => _action('cancel', status),
            child: const Text('Cancel Ride'),
          ),
      ],
    );
  }
}

class _ActiveRideLocation extends StatelessWidget {
  const _ActiveRideLocation({
    required this.trip,
    required this.driver,
    required this.showDriverPosition,
    required this.stageTitle,
    required this.canNavigate,
  });

  final WorkspaceRow trip;
  final DriverPosition? driver;
  final bool showDriverPosition;
  final String stageTitle;
  final bool canNavigate;

  Future<void> _navigate(BuildContext context, Uri url) async {
    final confirmed = await workspaceConfirm(
      context,
      'Open Google Maps?',
      'The selected stop coordinates will be sent to Google Maps.',
    );
    if (!context.mounted || !confirmed) return;
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } on Exception {
      // Show the same feedback when platform URL handling is unavailable.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open Google Maps.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pickup = readCoordinates(trip['pickup_lat'], trip['pickup_lng']);
    final destination = readCoordinates(
      trip['dropoff_lat'],
      trip['dropoff_lng'],
    );
    final position = driver;
    final age = position == null
        ? null
        : DateTime.now().difference(position.updatedAt);
    final recent =
        age != null && !age.isNegative && age < const Duration(minutes: 5);
    final toDestination = trip['status'] == 'in_progress';
    final nextStop = toDestination ? destination : pickup;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (RideMap.configured && pickup != null && destination != null)
          Stack(
            alignment: Alignment.topCenter,
            children: [
              RideMap(
                key: ValueKey(trip['id']),
                pickup: pickup,
                destination: destination,
                driver: recent ? position?.point : null,
                height: (MediaQuery.sizeOf(context).height * .42).clamp(
                  270.0,
                  400.0,
                ),
              ),
              Positioned(
                top: 12,
                left: 12,
                right: 12,
                child: IgnorePointer(
                  child: Center(
                    child: Chip(
                      avatar: const Icon(Icons.local_taxi_outlined, size: 16),
                      label: Text(
                        stageTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        if (canNavigate && nextStop != null && RideDirectionsDrawer.configured)
          FilledButton.icon(
            onPressed: () => workspaceDrawer<void>(
              context,
              RideDirectionsDrawer(destination: nextStop),
            ),
            icon: const Icon(Icons.alt_route),
            label: const Text('In-app Directions'),
          ),
        if (canNavigate && nextStop != null)
          OutlinedButton.icon(
            onPressed: () => _navigate(context, rideNavigationUrl(nextStop)),
            icon: const Icon(Icons.directions_outlined),
            label: Text(
              toDestination
                  ? 'Google Maps to Destination'
                  : 'Google Maps to Pickup',
            ),
          ),
        if (position != null)
          ListTile(
            leading: const Icon(Icons.location_on_outlined),
            title: Text(
              recent
                  ? 'Last reported driver position'
                  : 'Driver position is out of date',
            ),
            subtitle: Text(
              MaterialLocalizations.of(context).formatTimeOfDay(
                TimeOfDay.fromDateTime(position.updatedAt.toLocal()),
              ),
            ),
          ),
        if (showDriverPosition &&
            position == null &&
            trip['driver_user_id'] != null)
          const ListTile(
            leading: Icon(Icons.location_off_outlined),
            title: Text('Driver position unavailable'),
          ),
      ],
    );
  }
}
