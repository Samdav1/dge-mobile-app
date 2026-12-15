import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_app_bar.dart';
import '../data/workspace_api.dart';
import 'ride_ui.dart';
import 'workspace_ui.dart';

enum _TripRole { rider, driver }

final FutureProviderFamily<List<WorkspaceRow>, _TripRole> _history =
    FutureProvider.autoDispose.family<List<WorkspaceRow>, _TripRole>((
      ref,
      role,
    ) {
      final api = ref.watch(workspaceApiProvider);
      return role == _TripRole.driver
          ? api.listOptional('drivers/trips/my/driver')
          : api.list('drivers/trips/my/rider');
    }, retry: (_, _) => null);

({num amount, String label})? _fare(WorkspaceRow trip) {
  for (final (key, label) in [
    ('final_fare', 'Final fare'),
    ('negotiated_fare', 'Agreed fare'),
    ('estimated_fare', 'Estimated fare'),
  ]) {
    if (trip[key] case final num amount when amount.isFinite && amount >= 0) {
      return (amount: amount, label: label);
    }
  }
  return null;
}

String _tripAddress(WorkspaceRow trip, String fieldName, String fallback) {
  final address = field(trip, fieldName)?.trim();
  return address == null || address.isEmpty ? fallback : address;
}

final _postalCode = RegExp(r'\b[0-9]{6}\b');

String _shortAddress(String address) {
  final parts = <String>[];
  for (final raw in address.split(',')) {
    final part = raw.replaceAll(_postalCode, '').trim();
    if (part.isEmpty ||
        part.toLowerCase() == 'nigeria' ||
        (parts.isNotEmpty && parts.last.toLowerCase() == part.toLowerCase())) {
      continue;
    }
    parts.add(part);
  }
  return parts.isEmpty ? address : parts.join(', ');
}

String _tripDate(BuildContext context, WorkspaceRow trip) {
  final date = DateTime.tryParse(field(trip, 'requested_at') ?? '');
  return date == null
      ? 'Date unavailable'
      : MaterialLocalizations.of(context).formatMediumDate(date.toLocal());
}

class RideHistory extends ConsumerStatefulWidget {
  const RideHistory({super.key});

  @override
  ConsumerState<RideHistory> createState() => _RideHistoryState();
}

class _RideHistoryState extends ConsumerState<RideHistory> {
  _TripRole _role = _TripRole.rider;
  final _reviewed = <String>{};

  Future<void> _details(WorkspaceRow trip, _TripRole role) async {
    final id = field(trip, 'id');
    final canReview =
        role == _TripRole.rider &&
        id != null &&
        field(trip, 'status') == 'completed' &&
        !_reviewed.contains(id);
    final fare = _fare(trip);
    final result = await showRideDrawer<bool>(
      context,
      RideDrawer(
        title: 'Trip Receipt',
        subtitle: _tripDate(context, trip),
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _TripStatusChip(field(trip, 'status')),
          ),
          const SizedBox(height: 12),
          RideRouteSummary(
            pickup: _tripAddress(trip, 'pickup_address', 'Pickup'),
            destination: _tripAddress(trip, 'dropoff_address', 'Destination'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.payments_outlined),
            title: Text(
              fare == null ? 'Fare unavailable' : rideMoney(fare.amount),
            ),
            subtitle: fare == null ? null : Text(fare.label),
          ),
          if (field(
                trip,
                role == _TripRole.rider ? 'driver_name' : 'rider_name',
              )
              case final name?)
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(name),
              subtitle: Text(role == _TripRole.rider ? 'Driver' : 'Rider'),
            ),
          if (canReview)
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Rate This Ride'),
            ),
        ],
      ),
    );
    if (!mounted || result != true || !canReview) return;
    final saved = await workspaceDrawer<bool>(
      context,
      WorkspaceForm(
        title: 'Rate This Ride',
        fields: const ['Rating', 'Comment (optional)'],
        choices: const {
          'Rating': ['1', '2', '3', '4', '5'],
        },
        button: 'Submit Review',
        submit: (values) async {
          final rating = int.tryParse(values['Rating']!);
          if (rating == null || rating < 1 || rating > 5) {
            throw const WorkspaceFailure('Choose a rating from 1 to 5.');
          }
          await ref
              .read(workspaceApiProvider)
              .write(
                'drivers/trips/${Uri.encodeComponent(id)}/review',
                data: {
                  'rating': rating,
                  'comment': values['Comment (optional)']!,
                },
              );
        },
      ),
    );
    if (mounted && saved == true) {
      setState(() => _reviewed.add(id));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Ride review submitted.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = _history(_role);
    final theme = Theme.of(context);
    final background = theme.brightness == Brightness.dark
        ? rideNeutral(context)
        : const Color(0xFFEFECE6);
    final trips = ref.watch(provider);
    return RideDrawer(
      title: 'Trip History',
      headerActions: [
        IconButton(
          tooltip: 'Refresh trip history',
          icon: const Icon(Icons.refresh),
          onPressed: trips.isLoading ? null : () => ref.invalidate(provider),
        ),
      ],
      headerContent: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            for (final role in _TripRole.values)
              Expanded(
                child: Semantics(
                  selected: _role == role,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: _role == role
                          ? dgeGold
                          : Colors.transparent,
                      foregroundColor: _role == role
                          ? Colors.white
                          : theme.colorScheme.onSurface,
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    onPressed: () => setState(() => _role = role),
                    child: Text(
                      role == _TripRole.rider ? 'As Rider' : 'As Driver',
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      children: trips.when(
        loading: () => [const LinearProgressIndicator(minHeight: 2)],
        error: (error, _) => [
          WorkspaceError(error, () => ref.invalidate(provider)),
        ],
        data: (rows) => rows.isEmpty
            ? [const ListTile(title: Text('No trips for this role yet.'))]
            : [
                for (final trip in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 9),
                    child: _TripHistoryCard(
                      trip: trip,
                      onTap: () => _details(trip, _role),
                    ),
                  ),
              ],
      ),
    );
  }
}

class _TripHistoryCard extends StatelessWidget {
  const _TripHistoryCard({required this.trip, required this.onTap});

  final WorkspaceRow trip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final fare = _fare(trip);
    final outline = dark ? scheme.outlineVariant : const Color(0xFFECE8E1);
    return Material(
      color: dark ? rideNeutral(context) : const Color(0xFFF8F7F4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 7,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          _tripDate(context, trip),
                          style: theme.textTheme.labelMedium,
                        ),
                        _TripStatusChip(field(trip, 'status')),
                      ],
                    ),
                  ),
                  if (fare != null)
                    Semantics(
                      label: '${fare.label} ${rideMoney(fare.amount)}',
                      excludeSemantics: true,
                      child: Text(
                        rideMoney(fare.amount)
                            .replaceFirst(RegExp(r'\.00$'), ''),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                ],
              ),
              Divider(height: 17, color: outline),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        _stop(
                          _shortAddress(
                            _tripAddress(trip, 'pickup_address', 'Pickup'),
                          ),
                          dgeGold,
                        ),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(
                              start: 2.5,
                            ),
                            child: Column(
                              children: [
                                for (var i = 0; i < 2; i++)
                                  Container(
                                    width: 1,
                                    height: 2,
                                    margin: const EdgeInsets.symmetric(
                                      vertical: 1,
                                    ),
                                    color: scheme.outline,
                                  ),
                              ],
                            ),
                          ),
                        ),
                        _stop(
                          _shortAddress(
                            _tripAddress(
                              trip,
                              'dropoff_address',
                              'Destination',
                            ),
                          ),
                          scheme.onSurface,
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: 19,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stop(String address, Color color) => Row(
    spacing: 9,
    children: [
      SizedBox.square(
        dimension: 6,
        child: DecoratedBox(
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
      ),
      Expanded(
        child: Text(address, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    ],
  );
}

class _TripStatusChip extends StatelessWidget {
  const _TripStatusChip(this.status);

  final String? status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final (label, background, ink) = switch (status) {
      'completed' => (
        'Completed',
        dark ? const Color(0xFF123629) : const Color(0xFFECFDF5),
        dark ? const Color(0xFF83E0B9) : const Color(0xFF047857),
      ),
      'canceled' || 'cancelled' => (
        'Cancelled',
        dark ? const Color(0xFF47201E) : const Color(0xFFFEF2F2),
        dark ? const Color(0xFFFFB4A9) : const Color(0xFFB42318),
      ),
      _ => (
        workspaceStatus(status),
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
    };
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: background,
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Icon(Icons.circle, size: 5, color: ink),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(color: ink),
            ),
          ],
        ),
      ),
    );
  }
}
