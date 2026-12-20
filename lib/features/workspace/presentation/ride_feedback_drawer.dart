import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_app_bar.dart';
import '../../../core/widgets/dge_input.dart';
import '../data/ride_feedback.dart';
import '../data/workspace_api.dart';
import 'ride_ui.dart';
import 'workspace_ui.dart';

Future<bool?> showRideFeedback(
  BuildContext context, {
  required WorkspaceApi api,
  required WorkspaceRow trip,
  bool requiredAfterTrip = false,
}) => showRideDrawer<bool>(
  context,
  _RideFeedbackDrawer(
    api: api,
    trip: trip,
    requiredAfterTrip: requiredAfterTrip,
  ),
  dismissible: !requiredAfterTrip,
);

class _RideFeedbackDrawer extends ConsumerStatefulWidget {
  const _RideFeedbackDrawer({
    required this.api,
    required this.trip,
    required this.requiredAfterTrip,
  });

  final WorkspaceApi api;
  final WorkspaceRow trip;
  final bool requiredAfterTrip;

  @override
  ConsumerState<_RideFeedbackDrawer> createState() =>
      _RideFeedbackDrawerState();
}

class _RideFeedbackDrawerState extends ConsumerState<_RideFeedbackDrawer> {
  int _rating = 0;
  String _comment = '';
  bool _saving = false;
  String? _error;

  void _close([bool? result]) {
    final route = ModalRoute.of<bool>(context);
    final navigator = route?.navigator;
    if (route == null || navigator == null || !route.isActive) return;
    if (route.isCurrent) {
      navigator.pop(result);
    } else {
      navigator.removeRoute(route, result);
    }
  }

  Future<void> _submit() async {
    final id = field(widget.trip, 'id');
    if (id == null || _rating == 0 || _comment.trim().isEmpty || _saving) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(rideFeedbackProvider)
          .submit(widget.api, id, rating: _rating, comment: _comment.trim());
      if (mounted) _close(true);
    } on WorkspaceFailure catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(workspaceApiProvider, (_, api) {
      if (!identical(api, widget.api)) _close();
    });
    final theme = Theme.of(context);
    final trip = widget.trip;
    final name = field(trip, 'driver_name');
    const labels = ['Poor', 'Fair', 'Good', 'Very good', 'Excellent'];
    return PopScope(
      canPop: !widget.requiredAfterTrip && !_saving,
      child: RideDrawer(
        title: widget.requiredAfterTrip ? 'Trip Completed' : 'Rate This Ride',
        subtitle: name == null
            ? 'How was your ride?'
            : 'How was your ride with $name?',
        showClose: !widget.requiredAfterTrip,
        busy: _saving,
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            if (_error case final message?)
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            RidePrimaryButton(
              label: 'Submit Feedback',
              icon: Icons.arrow_forward,
              loading: _saving,
              onPressed: _rating == 0 || _comment.trim().isEmpty
                  ? null
                  : _submit,
            ),
          ],
        ),
        children: [
          if (widget.requiredAfterTrip) ...[
            RidePanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RideRouteSummary(
                    pickup: field(trip, 'pickup_address') ?? 'Pickup',
                    destination:
                        field(trip, 'dropoff_address') ?? 'Destination',
                  ),
                  if (trip['final_fare'] case final num fare) ...[
                    const Divider(),
                    Text(
                      'Final fare · ${rideMoney(fare)}',
                      style: theme.textTheme.titleMedium,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          Text('Rate your driver', style: theme.textTheme.titleMedium),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: Row(
                children: [
                  for (var star = 1; star <= 5; star++)
                    Expanded(
                      child: Semantics(
                        selected: star == _rating,
                        child: IconButton(
                          tooltip: star == 1 ? '1 star' : '$star stars',
                          color: star <= _rating
                              ? dgeGold
                              : theme.colorScheme.onSurfaceVariant,
                          iconSize: 29,
                          onPressed: _saving
                              ? null
                              : () {
                                  unawaited(HapticFeedback.selectionClick());
                                  setState(() => _rating = star);
                                },
                          icon: Icon(
                            star <= _rating
                                ? Icons.star_rounded
                                : Icons.star_border_rounded,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Text(
            _rating == 0 ? 'Select a star rating' : labels[_rating - 1],
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          DgeInput(
            label: 'Your feedback (required)',
            hint: 'Tell us how the ride went',
            maxLines: 3,
            maxLength: 300,
            enabled: !_saving,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (value) => setState(() => _comment = value),
          ),
        ],
      ),
    );
  }
}
