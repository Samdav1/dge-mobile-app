import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:material_ui/material_ui.dart';

import '../data/workspace_api.dart';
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

String _fare(WorkspaceRow trip) {
  for (final (key, label) in [
    ('final_fare', 'Final fare'),
    ('negotiated_fare', 'Agreed fare'),
    ('estimated_fare', 'Estimated fare'),
  ]) {
    if (trip[key] case final num amount when amount.isFinite && amount >= 0) {
      return '$label · ₦${amount.toStringAsFixed(2)}';
    }
  }
  return 'Fare unavailable';
}

String _route(WorkspaceRow trip) =>
    '${field(trip, 'pickup_address') ?? 'Pickup'} → '
    '${field(trip, 'dropoff_address') ?? 'Destination'}';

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
    final result = await workspaceDrawer<bool>(
      context,
      WorkspaceDrawer(
        title: 'Trip Details',
        children: [
          ListTile(
            leading: const Icon(Icons.route_outlined),
            title: Text(_route(trip)),
            subtitle: Text(workspaceStatus(field(trip, 'status'))),
          ),
          ListTile(
            leading: const Icon(Icons.payments_outlined),
            title: Text(_fare(trip)),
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
    final localizations = MaterialLocalizations.of(context);
    return WorkspaceDrawer(
      title: 'Trip History',
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final role in _TripRole.values)
              ChoiceChip(
                label: Text(role == _TripRole.rider ? 'As Rider' : 'As Driver'),
                selected: _role == role,
                onSelected: (_) => setState(() => _role = role),
              ),
            IconButton(
              tooltip: 'Refresh trip history',
              icon: const Icon(Icons.refresh),
              onPressed: () => ref.invalidate(provider),
            ),
          ],
        ),
        ref
            .watch(provider)
            .when(
              loading: () => const LinearProgressIndicator(),
              error: (error, _) =>
                  WorkspaceError(error, () => ref.invalidate(provider)),
              data: (trips) {
                if (trips.isEmpty) {
                  return const ListTile(
                    title: Text('No trips for this role yet.'),
                  );
                }
                return Column(
                  children: [
                    for (final trip in trips)
                      ListTile(
                        leading: const Icon(Icons.local_taxi_outlined),
                        title: Text(_route(trip)),
                        subtitle: Text(
                          [
                            workspaceStatus(field(trip, 'status')),
                            if (DateTime.tryParse(
                                  field(trip, 'requested_at') ?? '',
                                )
                                case final date?)
                              localizations.formatMediumDate(date.toLocal()),
                          ].join(' · '),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _details(trip, _role),
                      ),
                  ],
                );
              },
            ),
      ],
    );
  }
}
