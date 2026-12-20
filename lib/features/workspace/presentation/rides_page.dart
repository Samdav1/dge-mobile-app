import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/dge_app_bar.dart';
import '../data/ride_directions.dart';
import '../data/ride_feedback.dart';
import '../data/workspace_api.dart';
import '../data/ride_tracking.dart';
import '../data/ride_socket.dart';
import '../../auth/presentation/auth_controller.dart';
import 'ride_map.dart';
import 'ride_directions_drawer.dart';
import 'ride_feedback_drawer.dart';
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

final FutureProvider<String?> _rideViewer = FutureProvider.autoDispose<String?>(
  (ref) async {
    final viewer = field(
      await ref.watch(workspaceApiProvider).read('users/me'),
      'id',
    );
    if (ref.mounted && viewer != null) ref.keepAlive();
    return viewer;
  },
  retry: (_, _) => null,
);

final FutureProvider<
  ({WorkspaceRow? trip, String? user, DriverPosition? driver})
>
_activeTrip =
    FutureProvider.autoDispose<
      ({WorkspaceRow? trip, String? user, DriverPosition? driver})
    >((ref) async {
      final api = ref.watch(workspaceApiProvider);
      final trip = await api.readOptional('drivers/trips/active');
      final user = trip == null || !ref.mounted
          ? null
          : await ref.watch(_rideViewer.future);
      DriverPosition? driver;
      if (trip != null) {
        try {
          driver = await readAssignedDriverPosition(api, trip, user);
        } on WorkspaceFailure {
          // Missing location data must not block trip details.
        }
      }
      if (ref.mounted && trip != null) {
        final timer = Timer(const Duration(seconds: 8), ref.invalidateSelf);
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
  Timer? _locationUpdate;
  RideSocketEvent? _latestLocation;
  final _readingOutcomes = <(WorkspaceApi, String)>{};

  bool _showDriverMode = false;
  final _localDriver =
      ValueNotifier<({String tripId, DriverPosition position})?>(null);
  RideSocketEvent? _counter;
  String? _counterSession;
  bool _acceptingCounter = false;

  final _shownOutcomes = <(String, String)>{};
  bool _detailsOpen = false;
  bool _outcomeOpen = false;
  ({WorkspaceRow trip, WorkspaceApi api, bool rider})? _pendingOutcome;

  Future<void> _showTripDetails(String id) async {
    if (_detailsOpen) return;
    final api = ref.read(workspaceApiProvider);
    final viewer = ref.read(_activeTrip).value?.user;
    _detailsOpen = true;
    try {
      final result = await showRideDrawer<WorkspaceRow>(
        context,
        _RideStageDrawer(tripId: id),
      );
      if (mounted && result != null) _queueOutcome(result, api, viewer);
    } finally {
      _detailsOpen = false;
      if (mounted) unawaited(_showOutcome());
    }
  }

  Future<void> _readOutcome(String id, WorkspaceApi api, String? viewer) async {
    final key = (api, id);
    if (_shownOutcomes.contains((id, 'completed')) ||
        !_readingOutcomes.add(key)) {
      return;
    }
    try {
      final trip = await api.readOptional(
        'drivers/trips/${Uri.encodeComponent(id)}',
      );
      if (!mounted ||
          trip == null ||
          !identical(api, ref.read(workspaceApiProvider))) {
        return;
      }
      final currentViewer =
          viewer ??
          (trip['status'] == 'completed'
              ? await ref.read(_rideViewer.future)
              : null);
      if (mounted) _queueOutcome(trip, api, currentViewer);
    } on WorkspaceFailure {
      // A ride can disappear after switching accounts or going offline.
    } finally {
      _readingOutcomes.remove(key);
    }
  }

  void _queueOutcome(WorkspaceRow trip, WorkspaceApi api, String? viewer) {
    final id = field(trip, 'id');
    final status = field(trip, 'status');
    if (!identical(api, ref.read(workspaceApiProvider)) ||
        id == null ||
        status == null ||
        !const {
          'accepted',
          'completed',
          'cancelled',
          'canceled',
        }.contains(status) ||
        !_shownOutcomes.add((id, status))) {
      return;
    }
    if (_pendingOutcome?.trip['status'] == 'completed' &&
        status == 'accepted') {
      return;
    }
    _pendingOutcome = (
      trip: trip,
      api: api,
      rider: viewer != null && viewer == field(trip, 'rider_id'),
    );
    unawaited(_showOutcome());
  }

  Future<void> _showOutcome() async {
    if (!mounted || _detailsOpen || _outcomeOpen) return;
    final outcome = _pendingOutcome;
    if (outcome == null || ModalRoute.of(context)?.isCurrent != true) return;
    _pendingOutcome = null;
    final (:trip, :api, :rider) = outcome;
    if (!identical(api, ref.read(workspaceApiProvider))) return;
    _outcomeOpen = true;
    try {
      final id = field(trip, 'id');
      final needsFeedback =
          rider &&
          trip['status'] == 'completed' &&
          id != null &&
          !await ref.read(rideFeedbackProvider).reviewed(id);
      if (!mounted || !identical(api, ref.read(workspaceApiProvider))) return;
      if (ModalRoute.of(context)?.isCurrent != true) {
        _pendingOutcome ??= outcome;
        return;
      }
      if (needsFeedback) {
        final saved = await showRideFeedback(
          context,
          api: api,
          trip: trip,
          requiredAfterTrip: true,
        );
        if (mounted && saved == true) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Thanks for sharing your feedback.')),
          );
        }
      } else {
        await showRideDrawer<void>(context, _RideOutcomeDrawer(trip: trip));
      }
    } finally {
      _outcomeOpen = false;
      if (mounted) unawaited(_showOutcome());
    }
  }

  @override
  void dispose() {
    _locationUpdate?.cancel();
    _localDriver.dispose();
    super.dispose();
  }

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
  (WorkspaceApi, String)? _loadingIncoming;
  (WorkspaceApi, String)? _queuedIncoming;
  bool _incomingWithdrawn = false;

  Future<void> _readIncoming(String id) async {
    final api = ref.read(workspaceApiProvider);
    final key = (api, id);
    if (key == _loadingIncoming ||
        (identical(api, _incomingSession) && field(_incoming, 'id') == id)) {
      return;
    }
    if (_loadingIncoming != null) {
      _queuedIncoming = key;
      return;
    }
    _loadingIncoming = key;
    _incomingWithdrawn = false;
    try {
      final request = await readAssignedRideRequest(api, id);
      if (!mounted ||
          _incomingWithdrawn ||
          !identical(ref.read(workspaceApiProvider), api)) {
        return;
      }
      setState(() {
        _incoming = request;
        _incomingSession = api;
      });
      ref.invalidate(_activeTrip);
    } on WorkspaceFailure {
      // Ignore requests this account cannot act on.
    } finally {
      _loadingIncoming = null;
      final next = _queuedIncoming;
      _queuedIncoming = null;
      if (mounted &&
          next != null &&
          identical(next.$1, ref.read(workspaceApiProvider))) {
        unawaited(_readIncoming(next.$2));
      }
    }
  }

  Future<void> _reviewIncoming(WorkspaceRow request) async {
    if (_detailsOpen) return;
    final api = ref.read(workspaceApiProvider);
    _detailsOpen = true;
    try {
      final result = await showRideDrawer<IncomingRideResult>(
        context,
        IncomingRideDrawer(request: request),
      );
      if (!mounted ||
          result == null ||
          !identical(api, ref.read(workspaceApiProvider))) {
        return;
      }
      if (result != IncomingRideResult.countered &&
          field(_incoming, 'id') == field(request, 'id')) {
        setState(() => _incoming = null);
      }
      if (result == IncomingRideResult.declined) {
        _queueOutcome({...request, 'status': 'cancelled'}, api, null);
      } else {
        final message = result == IncomingRideResult.accepted
            ? 'Ride accepted. Head to the pickup.'
            : 'Counteroffer sent.';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
      ref.invalidate(_activeTrip);
    } finally {
      _detailsOpen = false;
      if (mounted) unawaited(_showOutcome());
    }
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
      if (_loadingIncoming?.$2 == event.tripId) _incomingWithdrawn = true;
      if (_queuedIncoming?.$2 == event.tripId) _queuedIncoming = null;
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
      if (event.tripId case final tripId? when event.type == 'ride_completed') {
        unawaited(
          _readOutcome(tripId, ref.read(workspaceApiProvider), active?.user),
        );
      }
      if ((id != null && (event.tripId == null || event.tripId == id)) ||
          (id == null && event.type == 'ride_accepted')) {
        ref.invalidate(_activeTrip);
      }
      return;
    }
    if (trip == null || positionForRide(event, trip, active?.user) == null) {
      return;
    }
    _latestLocation = event;
    final api = ref.read(workspaceApiProvider);
    _locationUpdate ??= Timer(const Duration(milliseconds: 500), () {
      _locationUpdate = null;
      final latest = _latestLocation;
      _latestLocation = null;
      if (!mounted ||
          latest == null ||
          !identical(api, ref.read(workspaceApiProvider))) {
        return;
      }
      final current = ref.read(_activeTrip).value;
      final currentTrip = current?.trip;
      final currentId = field(currentTrip, 'id');
      if (currentTrip == null || currentId == null) return;
      final position = positionForRide(latest, currentTrip, current?.user);
      if (position == null) return;
      setState(
        () => _live = (
          tripId: currentId,
          driverId: field(currentTrip, 'driver_id'),
          viewerId: current?.user,
          position: position,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (ModalRoute.of(context)?.isCurrent == true && _pendingOutcome != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_showOutcome()),
      );
    }
    ref.listen(_rideSocket, (_, state) {
      if (state case AsyncData(:final value)) _onSocketEvent(value);
    });
    ref.listen(_activeTrip, (previous, next) {
      if (next is! AsyncData) return;
      final oldTrip = previous?.value?.trip;
      final oldId = field(oldTrip, 'id');
      final newTrip = next.value?.trip;
      final api = ref.read(workspaceApiProvider);
      if (oldId != null && oldId != field(newTrip, 'id')) {
        unawaited(_readOutcome(oldId, api, previous?.value?.user));
      } else if (newTrip != null) {
        final rider = field(newTrip, 'rider_id');
        if (rider != null &&
            next.value?.user == rider &&
            field(oldTrip, 'status') == 'pending' &&
            const {'active', 'en_route'}.contains(field(newTrip, 'status'))) {
          _queueOutcome({...newTrip, 'status': 'accepted'}, api, rider);
        } else {
          _queueOutcome(newTrip, api, next.value?.user);
        }
      }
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
          return Column(
            children: [
              Expanded(
                child: RefreshIndicator(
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
                      ValueListenableBuilder(
                        valueListenable: _localDriver,
                        builder: (_, local, _) => _ActiveRideLocation(
                          trip: trip,
                          stageTitle: stage,
                          driver: isDriver && local?.tripId == id
                              ? local?.position
                              : useLive
                              ? live.position
                              : result.driver,
                          showDriverPosition: isRider || isDriver,
                          canNavigate: isDriver && tracksAssignedDriver(status),
                          onReviewCompletion:
                              isDriver && status == 'in_progress' && id != null
                              ? () => _showTripDetails(id)
                              : null,
                        ),
                      ),
                      if (id != null &&
                          canShareDriverLocation(trip, result.user))
                        DriverLocationControl(
                          key: ValueKey((id, result.user)),
                          trip: trip,
                          viewerId: result.user,
                          refreshing: activeTrip.isLoading,
                          onPosition: (position) =>
                              _localDriver.value = position == null
                              ? null
                              : (tripId: id, position: position),
                        ),
                      _RideOverview(
                        trip: trip,
                        status: status,
                        isDriver: isDriver,
                        onShare: isRider && tracksAssignedDriver(status)
                            ? () => _shareTrip(context, trip)
                            : null,
                        onDetails: null,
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
                            trailing: const Icon(
                              Icons.chevron_right,
                              color: dgeGold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (id != null)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: RidePrimaryButton(
                        label: _rideDetailsLabel(status, isDriver),
                        icon: Icons.arrow_forward,
                        onPressed: () => _showTripDetails(id),
                      ),
                    ),
                  ),
                ),
            ],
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

String _rideDetailsLabel(String? status, bool isDriver) => switch (status) {
  'pending' => 'Manage Request',
  'active' || 'en_route' when !isDriver => 'Track Driver',
  'arrived' when !isDriver => 'Meet Driver',
  _ => 'View Trip Details',
};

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
    final button = actionLabel ?? _rideDetailsLabel(status, isDriver);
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
            if (onDetails != null)
              TextButton(
                onPressed: onDetails,
                child: const Text('Track Driver'),
              ),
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
      final updated = await api.write(
        'drivers/trips/${Uri.encodeComponent(widget.tripId)}/$action',
      );
      if (mounted && identical(api, ref.read(workspaceApiProvider))) {
        if (action == 'complete' || action == 'cancel') {
          Navigator.pop<WorkspaceRow>(context, {
            ...?active.value?.trip,
            ...?updated,
            'status': action == 'complete' ? 'completed' : 'cancelled',
          });
        }
        ref.invalidate(_activeTrip);
      }
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(_activeTrip, (_, next) {
      if (_busy || next is! AsyncData) {
        return;
      }
      final trip = next.value?.trip;
      if (field(trip, 'id') == widget.tripId &&
          !const {
            'completed',
            'cancelled',
            'canceled',
          }.contains(field(trip, 'status'))) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_busy && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context);
        }
      });
    });
    final active = ref.watch(_activeTrip);
    final result = active.value;
    final trip = result?.trip;
    if (active.hasError || trip == null || field(trip, 'id') != widget.tripId) {
      return RideDrawer(
        title: 'Ride Details',
        children: [
          if (active.isLoading)
            const LinearProgressIndicator(color: dgeGold)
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

class _RideOutcomeDrawer extends StatelessWidget {
  const _RideOutcomeDrawer({required this.trip});

  final WorkspaceRow trip;

  @override
  Widget build(BuildContext context) {
    final complete = trip['status'] == 'completed';
    final accepted = trip['status'] == 'accepted';
    final fare = trip['final_fare'];
    return RideDrawer(
      title: accepted
          ? 'Ride Accepted'
          : complete
          ? 'Trip Completed'
          : 'Ride Cancelled',
      footer: RidePrimaryButton(
        label: accepted ? 'Track Driver' : 'Done',
        onPressed: () => Navigator.pop(context),
      ),
      children: [
        Icon(
          complete || accepted
              ? Icons.check_circle_outline
              : Icons.cancel_outlined,
          color: dgeGold,
          size: 46,
        ),
        const SizedBox(height: 14),
        RidePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (accepted) ...[
                const Text('Your driver is on the way.'),
                const SizedBox(height: 8),
              ],
              _TripRoute(trip),
              if (complete && fare is num) ...[
                const Divider(),
                Text(
                  'Final fare · ${rideMoney(fare)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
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
    if (now.difference(position.updatedAt) >= const Duration(minutes: 1)) {
      return;
    }
    final previous = _routeOrigin;
    if (previous != null &&
        _routedAt != null &&
        (now.difference(_routedAt!) < const Duration(seconds: 15) ||
            const Distance().as(LengthUnit.Meter, previous, position.point) <
                80)) {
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
        age != null &&
        age >= const Duration(seconds: -5) &&
        age < const Duration(minutes: 1);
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
    final route = origin != null && target != null && origin != target
        ? ref.watch(rideDirectionsProvider((origin, target))).value
        : null;
    final tripRoute =
        toDestination &&
            pickup != null &&
            destination != null &&
            pickup != destination
        ? ref.watch(rideDirectionsProvider((pickup, destination))).value
        : null;
    final progress = recent && position != null && tripRoute != null
        ? rideRouteProgress(tripRoute.points, position.point)
        : null;
    final segment = trackApproach && position != null && route != null
        ? rideRouteProgress(route.points, position.point)
        : null;
    final eta = route?.seconds;
    final nextStopLabel = toDestination ? 'destination' : 'pickup';
    final estimatedSeconds = eta != null && trackApproach
        ? eta * (1 - (segment ?? 0))
        : null;
    final elapsedSince =
        _dateField(trip, 'started_at') ??
        _dateField(trip, 'accepted_at') ??
        _dateField(trip, 'requested_at');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pickup != null && destination != null)
          Stack(
            alignment: Alignment.topCenter,
            children: [
              RideMap(
                key: ValueKey(trip['id']),
                pickup: pickup,
                destination: destination,
                driver: position?.point,
                driverLabel: recent
                    ? 'Live driver position'
                    : 'Last known driver position',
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
        if (elapsedSince != null ||
            estimatedSeconds != null ||
            progress != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: RidePanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (elapsedSince != null)
                        _RideElapsed(
                          since: elapsedSince,
                          label: trip['started_at'] != null
                              ? 'Trip time'
                              : trip['accepted_at'] != null
                              ? 'Since acceptance'
                              : 'Since request',
                        ),
                      if (estimatedSeconds != null)
                        rideBadge(
                          context,
                          Icons.access_time,
                          '${rideEta(estimatedSeconds)} to $nextStopLabel',
                        ),
                    ],
                  ),
                  if (progress != null) ...[
                    const SizedBox(height: 10),
                    LinearProgressIndicator(
                      value: progress,
                      semanticsLabel: 'Progress to destination',
                      color: dgeGold,
                      minHeight: 3,
                    ),
                  ],
                ],
              ),
            ),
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
                if (estimatedSeconds == null && straightLineKm != null)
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

DateTime? _dateField(WorkspaceRow row, String key) =>
    DateTime.tryParse(field(row, key) ?? '');

class _RideElapsed extends StatefulWidget {
  const _RideElapsed({required this.since, required this.label});

  final DateTime since;
  final String label;

  @override
  State<_RideElapsed> createState() => _RideElapsedState();
}

class _RideElapsedState extends State<_RideElapsed> {
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = DateTime.now().difference(widget.since);
    final seconds = elapsed.isNegative ? 0 : elapsed.inSeconds;
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    final remainder = (seconds % 60).toString().padLeft(2, '0');
    return rideBadge(
      context,
      Icons.timer_outlined,
      '${widget.label} · $minutes:$remainder',
    );
  }
}
