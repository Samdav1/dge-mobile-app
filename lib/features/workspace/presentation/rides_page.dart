import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/dge_app_bar.dart';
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
import 'inbox_page.dart';
import 'voice_call_drawer.dart';
import 'workspace_ui.dart';
import 'ride_booking.dart';
import 'ride_history.dart';
import 'ride_ui.dart';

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

  bool _showDriverMode = false;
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
      'Accept the proposed fare of ${rideMoney(offer.counterFare!)}?',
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

    final api = ref.read(workspaceApiProvider);
    final path = 'drivers/trips/${Uri.encodeComponent(id)}';
    setState(() => _acceptingCounter = true);
    try {
      final latest = await api.read(path);
      if (!mounted || !identical(api, ref.read(workspaceApiProvider))) return;
      if (_counter != offer ||
          latest?['status'] != 'pending' ||
          latest?['rider_id'] != active?.user ||
          latest?['negotiated_fare'] != offer.counterFare) {
        throw const WorkspaceFailure(
          'The fare changed. Review the latest offer.',
        );
      }
      await api.write('$path/accept_counter');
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
    final result = await showRideDrawer<IncomingRideResult>(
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

  @override
  Widget build(BuildContext context) {
    ref.listen(_rideSocket, (_, state) {
      if (state case AsyncData(:final value)) _onSocketEvent(value);
    });
    final activeTrip = ref.watch(_activeTrip);
    final showAppBar = activeTrip.value?.trip != null || !activeTrip.hasValue;
    return Scaffold(
      backgroundColor: rideCanvas(context),
      appBar: showAppBar
          ? DgeAppBar(
              title: 'DGE Rides',
              onBack: () => Navigator.maybePop(context),
              backgroundColor: rideSurface(context),
              actions: [
                IconButton(
                  tooltip: 'Trip History',
                  onPressed: () =>
                      workspaceDrawer<void>(context, const RideHistory()),
                  icon: const Icon(Icons.history),
                ),
              ],
            )
          : null,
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
          final request = showIncoming
              ? incoming
              : isDriver && status == 'pending'
              ? trip
              : null;
          if (trip == null || request != null) {
            final driverMode = _showDriverMode || request != null;
            Widget header(VoidCallback onBack) => _RideModeBar(
              driverMode: driverMode,
              onBack: onBack,
              onChanged: request == null
                  ? (value) => setState(() => _showDriverMode = value)
                  : null,
            );
            return SafeArea(
              top: !showAppBar,
              bottom: false,
              child: driverMode
                  ? ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (!showAppBar) ...[
                          header(() => Navigator.maybePop(context)),
                          const SizedBox(height: 12),
                        ],
                        if (request != null) ...[
                          _ActiveRideLocation(
                            trip: request,
                            stageTitle: 'Incoming Ride Request',
                            driver: null,
                            showDriverPosition: false,
                            canNavigate: false,
                          ),
                          _RideOverview(
                            trip: request,
                            status: 'pending',
                            isDriver: true,
                            onDetails: () => _reviewIncoming(request),
                            actionLabel: 'Review Ride Request',
                          ),
                        ] else
                          const RidePanel(
                            child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                Icons.notifications_none,
                                color: dgeGold,
                              ),
                              title: Text('No incoming rides'),
                              subtitle: Text(
                                'Assigned ride requests appear here.',
                              ),
                            ),
                          ),
                        TextButton.icon(
                          onPressed: () => workspaceDrawer<void>(
                            context,
                            const RideHistory(),
                          ),
                          icon: const Icon(Icons.history),
                          label: const Text('Trip History'),
                        ),
                      ],
                    )
                  : RideBooking(
                      header: header,
                      onBooked: () => ref.invalidate(_activeTrip),
                    ),
            );
          }

          final stage = _stageTitle(status, isDriver: isDriver);
          return RefreshIndicator(
            color: dgeGold,
            onRefresh: () async {
              try {
                ref.invalidate(_activeTrip);
                await ref.read(_activeTrip.future);
              } on WorkspaceFailure {
                // The provider renders the refresh error.
              }
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                _ActiveRideLocation(
                  trip: trip,
                  stageTitle: stage,
                  driver: useLive ? live.position : result.driver,
                  showDriverPosition: isRider,
                  canNavigate: isDriver && tracksAssignedDriver(status),
                  onReviewCompletion:
                      isDriver && status == 'in_progress' && id != null
                      ? () => showRideDrawer<void>(
                          context,
                          _RideStageDrawer(tripId: id),
                        )
                      : null,
                ),
                _RideOverview(
                  trip: trip,
                  status: status,
                  isDriver: isDriver,
                  onShare: isRider && tracksAssignedDriver(status)
                      ? () => _shareTrip(context, trip)
                      : null,
                  onDetails: id == null
                      ? null
                      : () => showRideDrawer<void>(
                          context,
                          _RideStageDrawer(tripId: id),
                        ),
                ),
                if (showOffer && offer != null) ...[
                  const SizedBox(height: 10),
                  RidePanel(
                    highlighted: true,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Driver Counteroffer'),
                      subtitle: Text(rideMoney(offer.counterFare!)),
                      onTap: _acceptingCounter
                          ? null
                          : () => _acceptCounter(offer),
                      trailing: const Icon(Icons.chevron_right, color: dgeGold),
                    ),
                  ),
                ],
                if (canShareDriverLocation(trip, result.user))
                  DriverLocationControl(
                    key: ValueKey((id, result.user)),
                    trip: trip,
                    viewerId: result.user,
                    refreshing: activeTrip.isLoading,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _RideModeBar extends StatelessWidget {
  const _RideModeBar({
    required this.driverMode,
    required this.onBack,
    this.onChanged,
  });

  final bool driverMode;
  final VoidCallback onBack;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      IconButton.filled(
        tooltip: 'Back',
        style: IconButton.styleFrom(
          backgroundColor: rideSurface(context),
          foregroundColor: Theme.of(context).colorScheme.onSurface,
        ),
        onPressed: onBack,
        icon: const Icon(Icons.arrow_back),
      ),
      SegmentedButton<bool>(
        style: ButtonStyle(
          shape: const WidgetStatePropertyAll(StadiumBorder()),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 12),
          ),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? dgeGold
                : rideSurface(context),
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? Colors.white
                : Theme.of(context).colorScheme.onSurface,
          ),
        ),
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: false, label: Text('Rider')),
          ButtonSegment(value: true, label: Text('Driver')),
        ],
        selected: {driverMode},
        onSelectionChanged: onChanged == null
            ? null
            : (values) => onChanged!(values.single),
      ),
    ],
  );
}

Future<void> _shareTrip(BuildContext context, WorkspaceRow trip) async {
  final details = [
    'My DGE ride',
    if (field(trip, 'driver_name') case final driver?) 'Driver: $driver',
    if (field(trip, 'pickup_address') case final pickup?) 'Pickup: $pickup',
    if (field(trip, 'dropoff_address') case final destination?)
      'Destination: $destination',
    if (field(trip, 'id') case final id?) 'Trip reference: $id',
  ].join('\n');
  final box = context.findRenderObject();
  try {
    await SharePlus.instance.share(
      ShareParams(
        text: details,
        subject: 'My DGE ride',
        sharePositionOrigin: box is RenderBox
            ? box.localToGlobal(Offset.zero) & box.size
            : null,
      ),
    );
  } on Exception {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not share this ride.')),
      );
    }
  }
}

String _stageTitle(String? status, {required bool isDriver}) =>
    switch (status) {
      'pending' => isDriver ? 'Ride Requested' : 'Waiting for Driver',
      'active' => 'Ride Accepted',
      'en_route' => 'Driver En Route',
      'arrived' => isDriver ? 'Waiting for Passenger' : 'Driver Arrived',
      'awaiting_confirmation' =>
        isDriver ? 'Waiting for Pickup Confirmation' : 'Confirm Your Pickup',
      'in_progress' => 'Trip in Progress',
      _ => workspaceStatus(status),
    };

String _stageDescription(String? status, {required bool isDriver}) =>
    switch (status) {
      'pending' =>
        isDriver
            ? 'Review the route and fare before responding.'
            : 'Your ride request was sent. '
                  'We’re waiting for the driver to respond.',
      'active' || 'en_route' =>
        isDriver
            ? 'Head to the pickup point and mark your arrival.'
            : 'Your driver is heading to the pickup point.',
      'arrived' =>
        isDriver
            ? 'Start the trip when your passenger is ready.'
            : 'Your driver is waiting at the pickup point.',
      'awaiting_confirmation' =>
        isDriver
            ? 'Your passenger needs to confirm pickup.'
            : 'Confirm when you’ve met your driver and are ready to go.',
      'in_progress' =>
        isDriver
            ? 'Follow the route and complete the ride at your destination.'
            : 'You’re on your way to the destination.',
      _ => 'Review the latest trip details.',
    };

class _RideOverview extends ConsumerWidget {
  const _RideOverview({
    required this.trip,
    required this.status,
    required this.isDriver,
    required this.onDetails,
    this.actionLabel,
    this.onShare,
  });

  final WorkspaceRow trip;
  final String? status;
  final bool isDriver;
  final VoidCallback? onDetails;
  final String? actionLabel;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = _stageTitle(status, isDriver: isDriver);
    final tracking = !isDriver && (status == 'active' || status == 'en_route');
    final button =
        actionLabel ??
        switch (status) {
          'pending' => 'Manage Request',
          'active' || 'en_route' when !isDriver => 'Track Driver',
          'arrived' when !isDriver => 'Meet Driver',
          _ => 'View Trip Details',
        };
    final showVehicle = onShare != null && tracksAssignedDriver(status);
    final vehicle = showVehicle ? _activeVehicle(trip, ref) : null;
    final plate = showVehicle ? _licensePlate(trip, vehicle) : null;
    final pin = showVehicle ? _ridePin(trip) : null;
    final pending = status == 'pending' && !isDriver;
    final fare = trip['negotiated_fare'] ?? trip['estimated_fare'];
    final pickup = field(trip, 'pickup_address') ?? 'Pickup';
    final destination = field(trip, 'dropoff_address') ?? 'Destination';
    return RidePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.local_taxi_outlined, color: dgeGold),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(_stageDescription(status, isDriver: isDriver)),
          const SizedBox(height: 12),
          if (pending) ...[
            DecoratedBox(
              decoration: BoxDecoration(
                color: rideNeutral(context),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.route_outlined, color: dgeGold, size: 16),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '$pickup → $destination',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (fare is num) ...[
                      const SizedBox(width: 7),
                      Text(
                        rideMoney(fare),
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            const LinearProgressIndicator(
              color: dgeGold,
              minHeight: 2,
              semanticsLabel: 'Waiting for driver response',
            ),
            const SizedBox(height: 12),
          ],
          if (!pending) _TripRoute(trip),
          if (showVehicle &&
              (vehicle != null || plate != null || pin != null)) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (rideVehicleName(vehicle) case final name?)
                  rideBadge(context, Icons.directions_car_outlined, name),
                if (plate != null)
                  rideBadge(context, Icons.pin_outlined, plate),
                if (pin != null)
                  rideBadge(context, Icons.lock_outline, 'PIN: $pin'),
              ],
            ),
          ],
          const SizedBox(height: 12),
          _TripFacts(trip),
          if (tracking && status == 'en_route' && onShare != null) ...[
            const SizedBox(height: 12),
            RidePrimaryButton(
              label: 'Share Trip',
              icon: Icons.share_outlined,
              onPressed: onShare,
            ),
            TextButton(onPressed: onDetails, child: const Text('Track Driver')),
          ],
          if (onDetails != null &&
              !(status == 'en_route' && tracking && onShare != null)) ...[
            const SizedBox(height: 12),
            RidePrimaryButton(
              label: button,
              icon: Icons.arrow_forward,
              onPressed: onDetails,
            ),
          ],
        ],
      ),
    );
  }
}

WorkspaceRow? _activeVehicle(WorkspaceRow trip, WidgetRef ref) {
  final id = field(trip, 'driver_id');
  if (id == null) return null;
  return ref.watch(rideVehicleProvider(id)).value;
}

String? _licensePlate(WorkspaceRow trip, WorkspaceRow? vehicle) {
  final assigned = field(trip, 'driver_plate') ?? field(trip, 'plate_number');
  final registered = field(vehicle, 'plate_number');
  return assigned ??
      (registered == null ? null : 'Registered plate · $registered');
}

String? _ridePin(WorkspaceRow trip) {
  final pin = trip['ride_pin']?.toString();
  return pin != null && RegExp(r'^\d{4}$').hasMatch(pin) ? pin : null;
}

class _TripRoute extends StatelessWidget {
  const _TripRoute(this.trip);

  final WorkspaceRow trip;

  @override
  Widget build(BuildContext context) => RideRouteSummary(
    pickup: field(trip, 'pickup_address') ?? 'Pinned pickup location',
    destination: field(trip, 'dropoff_address') ?? 'Pinned destination',
  );
}

class _TripFacts extends StatelessWidget {
  const _TripFacts(this.trip);

  final WorkspaceRow trip;

  @override
  Widget build(BuildContext context) {
    final proposed = trip['status'] == 'pending'
        ? trip['negotiated_fare']
        : null;
    final fare = trip['final_fare'] ?? proposed ?? trip['estimated_fare'];
    final distance = trip['distance_km'];
    final fareLabel = trip['final_fare'] != null
        ? 'Final fare'
        : proposed != null
        ? 'Proposed fare'
        : 'Estimated fare';
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        if (distance is num)
          rideBadge(context, Icons.route_outlined, rideDistance(distance)),
        if (fare is num)
          rideBadge(
            context,
            Icons.payments_outlined,
            '$fareLabel · ${rideMoney(fare)}',
          ),
      ],
    );
  }
}

class _RideStageDrawer extends ConsumerStatefulWidget {
  const _RideStageDrawer({required this.tripId});

  final String tripId;

  @override
  ConsumerState<_RideStageDrawer> createState() => _RideStageDrawerState();
}

class _RideStageDrawerState extends ConsumerState<_RideStageDrawer> {
  bool _busy = false;
  String? _error;

  bool _openingChat = false;

  Future<void> _contact(
    String recipient,
    String name, {
    bool voice = false,
  }) async {
    if (_openingChat || _busy) return;
    final api = ref.read(workspaceApiProvider);
    setState(() {
      _openingChat = true;
      _error = null;
    });
    try {
      final row = await api.write(
        'conversations/create_conversations',
        data: {'type': 'private', 'recipient_id': recipient, 'title': name},
      );
      if (!mounted || !identical(api, ref.read(workspaceApiProvider))) return;
      final chatId = field(row, 'id');
      if (chatId == null) {
        throw const WorkspaceFailure('Could not open the conversation.');
      }
      if (voice) {
        final calls = ref.read(voiceCallProvider);
        if (calls == null) {
          throw const WorkspaceFailure(
            'Voice calls require the mobile app and an active connection.',
          );
        }
        calls.start(chatId, name);
        return;
      }
      await WorkspaceConversation.open(
        context,
        id: chatId,
        title: name,
        showPartnerName: true,
        listenForUpdates: true,
      );
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _openingChat = false);
    }
  }

  Future<void> _action(String action, String? status) async {
    if (_busy) return;
    final api = ref.read(workspaceApiProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final confirmed = await workspaceConfirm(
        context,
        _rideActions[action]!,
        switch (action) {
          'complete' => 'Confirm the trip has ended and settle the ride fare.',
          'cancel' => 'Cancel this trip and notify the other party?',
          'arrive' => 'Notify the passenger that you’re at the pickup point?',
          'start' => 'Ask your passenger to confirm pickup?',
          'confirm_start' =>
            'Confirm that you are with your driver and ready to go?',
          _ => 'Update this ride?',
        },
      );
      if (!mounted ||
          !confirmed ||
          !identical(api, ref.read(workspaceApiProvider)) ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final active = ref.read(_activeTrip);
      if (active.hasError ||
          field(active.value?.trip, 'id') != widget.tripId ||
          field(active.value?.trip, 'status') != status ||
          !_allowedRideAction(active.value?.trip, active.value?.user, action)) {
        setState(
          () => _error = 'The ride status changed. Review it and retry.',
        );
        return;
      }
      await api.write(
        'drivers/trips/${Uri.encodeComponent(widget.tripId)}/$action',
      );
      if (mounted) {
        ref.invalidate(_activeTrip);
        if (action == 'complete' || action == 'cancel') Navigator.pop(context);
      }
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
    if (active.hasError || trip == null || field(trip, 'id') != widget.tripId) {
      return RideDrawer(
        title: 'Ride Details',
        children: [
          if (active.isLoading)
            const LinearProgressIndicator(color: dgeGold, minHeight: 2)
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
    final status = field(trip, 'status');
    final action = _driverOrRiderAction(trip, viewer);
    final canCancel = _allowedRideAction(trip, viewer, 'cancel');
    final name = field(trip, isDriver ? 'rider_name' : 'driver_name');
    final recipient =
        tracksAssignedDriver(status) &&
            (isDriver || viewer == field(trip, 'rider_id'))
        ? field(trip, isDriver ? 'rider_id' : 'driver_user_id')
        : null;
    final actionLabel = action == 'arrive'
        ? 'I Have Arrived'
        : _rideActions[action];
    final riderTracking =
        !isDriver &&
        viewer != null &&
        viewer == field(trip, 'rider_id') &&
        tracksAssignedDriver(status);
    final vehicle = riderTracking ? _activeVehicle(trip, ref) : null;
    final plate = riderTracking ? _licensePlate(trip, vehicle) : null;
    final pin = riderTracking ? _ridePin(trip) : null;
    final nextStop = status == 'in_progress'
        ? readCoordinates(trip['dropoff_lat'], trip['dropoff_lng'])
        : readCoordinates(trip['pickup_lat'], trip['pickup_lng']);
    return PopScope(
      canPop: !_busy,
      child: RideDrawer(
        title: _stageTitle(status, isDriver: isDriver),
        subtitle: _stageDescription(status, isDriver: isDriver),
        busy: _busy,
        footer: actionLabel == null && !canCancel
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (action != null && actionLabel != null)
                    RidePrimaryButton(
                      label: actionLabel,
                      icon: action == 'start'
                          ? Icons.navigation_outlined
                          : Icons.check,
                      loading: _busy,
                      onPressed: () => _action(action, status),
                    ),
                  if (canCancel)
                    TextButton.icon(
                      onPressed: _busy ? null : () => _action('cancel', status),
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      ),
                      icon: const Icon(Icons.close),
                      label: Text(
                        status == 'pending' ? 'Cancel Request' : 'Cancel Ride',
                      ),
                    ),
                ],
              ),
        children: [
          if (riderTracking)
            _ActiveRideLocation(
              trip: trip,
              driver: result?.driver,
              showDriverPosition: true,
              stageTitle: _stageTitle(status, isDriver: false),
              canNavigate: false,
            ),
          if (plate != null || pin != null || vehicle != null) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (rideVehicleName(vehicle) case final name?)
                  rideBadge(context, Icons.directions_car_outlined, name),
                if (plate != null)
                  rideBadge(context, Icons.pin_outlined, plate),
                if (pin != null)
                  rideBadge(context, Icons.lock_outline, 'PIN: $pin'),
              ],
            ),
            const SizedBox(height: 10),
          ],
          _TripRoute(trip),
          const SizedBox(height: 10),
          _TripFacts(trip),
          if (name != null) ...[
            const SizedBox(height: 10),
            RidePanel(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: dgeGold.withValues(alpha: .15),
                  foregroundColor: dgeGold,
                  child: Text(name.characters.first.toUpperCase()),
                ),
                title: Text(name),
                subtitle: Text(isDriver ? 'Passenger' : 'Assigned driver'),
                trailing: recipient == null
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: isDriver
                                ? 'Call Passenger'
                                : 'Call Driver',
                            onPressed: _openingChat || _busy
                                ? null
                                : () => _contact(recipient, name, voice: true),
                            icon: const Icon(
                              Icons.call_outlined,
                              color: dgeGold,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Message $name',
                            onPressed: _openingChat || _busy
                                ? null
                                : () => _contact(recipient, name),
                            icon: _openingChat
                                ? const SizedBox.square(
                                    dimension: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: dgeGold,
                                    ),
                                  )
                                : const Icon(
                                    Icons.chat_bubble_outline,
                                    color: dgeGold,
                                  ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
          if (isDriver &&
              nextStop != null &&
              RideDirectionsDrawer.configured) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _busy
                  ? null
                  : () => showRideDrawer<void>(
                      context,
                      RideDirectionsDrawer(destination: nextStop),
                    ),
              icon: const Icon(Icons.alt_route, color: dgeGold),
              label: const Text('In-app Directions'),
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
}

String? _driverOrRiderAction(WorkspaceRow? trip, String? viewer) {
  if (viewer == null) return null;
  final isDriver = viewer == field(trip, 'driver_user_id');
  final isRider = viewer == field(trip, 'rider_id');
  return switch (field(trip, 'status')) {
    'active' || 'en_route' when isDriver => 'arrive',
    'arrived' when isDriver => 'start',
    'awaiting_confirmation' when isRider => 'confirm_start',
    'in_progress' when isDriver => 'complete',
    _ => null,
  };
}

bool _allowedRideAction(WorkspaceRow? trip, String? viewer, String action) {
  if (action != 'cancel') return _driverOrRiderAction(trip, viewer) == action;
  if (viewer == null ||
      (viewer != field(trip, 'rider_id') &&
          viewer != field(trip, 'driver_user_id'))) {
    return false;
  }
  return const {
    'pending',
    'active',
    'en_route',
    'arrived',
  }.contains(field(trip, 'status'));
}

class _ActiveRideLocation extends ConsumerStatefulWidget {
  const _ActiveRideLocation({
    required this.trip,
    required this.driver,
    required this.showDriverPosition,
    required this.stageTitle,
    required this.canNavigate,
    this.onReviewCompletion,
  });

  final WorkspaceRow trip;
  final DriverPosition? driver;
  final bool showDriverPosition;
  final String stageTitle;
  final bool canNavigate;
  final VoidCallback? onReviewCompletion;

  @override
  ConsumerState<_ActiveRideLocation> createState() =>
      _ActiveRideLocationState();
}

class _ActiveRideLocationState extends ConsumerState<_ActiveRideLocation> {
  LatLng? _routeOrigin;
  DateTime? _routedAt;

  @override
  void initState() {
    super.initState();
    _updateOrigin();
  }

  @override
  void didUpdateWidget(covariant _ActiveRideLocation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trip['id'] != widget.trip['id'] ||
        oldWidget.trip['status'] != widget.trip['status']) {
      _routeOrigin = null;
      _routedAt = null;
    }
    _updateOrigin();
  }

  void _updateOrigin() {
    final position = widget.driver;
    if (position == null) return;
    final now = DateTime.now();
    if (now.difference(position.updatedAt) >= const Duration(minutes: 5)) {
      return;
    }
    final previous = _routeOrigin;
    if (previous != null &&
        _routedAt != null &&
        (now.difference(_routedAt!) < const Duration(seconds: 25) ||
            const Distance().as(LengthUnit.Meter, previous, position.point) <
                225)) {
      return;
    }
    _routeOrigin = position.point;
    _routedAt = now;
  }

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
    final trip = widget.trip;
    final pickup = readCoordinates(trip['pickup_lat'], trip['pickup_lng']);
    final destination = readCoordinates(
      trip['dropoff_lat'],
      trip['dropoff_lng'],
    );
    final position = widget.driver;
    final age = position == null
        ? null
        : DateTime.now().difference(position.updatedAt);
    final recent =
        age != null && !age.isNegative && age < const Duration(minutes: 5);
    final toDestination = trip['status'] == 'in_progress';
    final nextStop = toDestination ? destination : pickup;
    final straightLineKm = recent && position != null && nextStop != null
        ? const Distance(roundResult: false)
              .as(LengthUnit.Kilometer, position.point, nextStop)
        : null;
    final trackApproach =
        recent && widget.showDriverPosition && _routeOrigin != null;
    final origin = trackApproach ? _routeOrigin : pickup;
    final target = trackApproach ? nextStop : destination;
    final route =
        widget.showDriverPosition &&
            RideMap.configured &&
            origin != null &&
            target != null &&
            origin != target
        ? ref.watch(rideDirectionsProvider((origin, target))).value
        : null;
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
                route: route?.points ?? const [],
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
                    child: rideBadge(
                      context,
                      recent ? Icons.gps_fixed : Icons.local_taxi_outlined,
                      widget.stageTitle,
                    ),
                  ),
                ),
              ),
            ],
          ),
        if (widget.canNavigate &&
            nextStop != null &&
            RideDirectionsDrawer.configured)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: RidePrimaryButton(
              onPressed: () async {
                final review = await showRideDrawer<bool>(
                  context,
                  RideDirectionsDrawer(
                    destination: nextStop,
                    showCompletion: widget.onReviewCompletion != null,
                  ),
                );
                if (context.mounted && review == true) {
                  widget.onReviewCompletion?.call();
                }
              },
              icon: Icons.alt_route,
              label: 'In-app Directions',
            ),
          ),
        if (widget.canNavigate && nextStop != null)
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
              [
                if (route?.seconds case final num seconds when trackApproach)
                  rideEta(seconds)
                else if (straightLineKm != null)
                  '${rideDistance(straightLineKm)} straight line',
                MaterialLocalizations.of(context).formatTimeOfDay(
                  TimeOfDay.fromDateTime(position.updatedAt.toLocal()),
                ),
              ].join(' · '),
            ),
          ),
        if (widget.showDriverPosition &&
            position == null &&
            trip['driver_user_id'] != null &&
            tracksAssignedDriver(trip['status']))
          const ListTile(
            leading: Icon(Icons.location_off_outlined),
            title: Text('Driver position unavailable'),
          ),
        const SizedBox(height: 10),
      ],
    );
  }
}
