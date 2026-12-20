import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_input.dart';
import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import 'workspace_ui.dart';

Color rideCanvas(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? Colors.black
    : const Color(0xFFF8F7F4);

Color rideSurface(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF191919)
    : Colors.white;

Color rideNeutral(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF292929)
    : const Color(0xFFF3F1EC);

String rideDistance(num km) =>
    km < .1 ? '< 0.1 km' : '${km.toStringAsFixed(1)} km';

String rideEta(num seconds) =>
    seconds < 60 ? '< 1 min' : '${(seconds / 60).ceil()} min';

String rideMoney(num value) {
  final [whole, decimal] = value.toStringAsFixed(2).split('.');
  final grouped = whole.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return '₦$grouped.$decimal';
}

Future<T?> showRideDrawer<T>(
  BuildContext context,
  Widget child, {
  bool dismissible = true,
}) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: dismissible,
  isDismissible: dismissible,
  enableDrag: dismissible,
  barrierColor: Colors.black54,
  backgroundColor: rideSurface(context),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
  ),
  builder: (_) => child,
);

class RideDrawer extends StatelessWidget {
  const RideDrawer({
    required this.title,
    required this.children,
    this.subtitle,
    this.headerContent,
    this.headerActions = const [],
    this.footer,
    this.busy = false,
    this.showClose = true,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? headerContent;
  final List<Widget> headerActions;
  final List<Widget> children;
  final Widget? footer;
  final bool busy;
  final bool showClose;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, showClose ? 0 : 18, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if (subtitle != null) Text(subtitle!),
                    ],
                  ),
                ),
                ...headerActions,
                if (showClose)
                  IconButton(
                    onPressed: busy ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                  ),
              ],
            ),
          ),
          if (headerContent case final header?)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: header,
            ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              children: children,
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(width: double.infinity, child: footer),
            ),
        ],
      ),
    ),
  );
}

class RidePanel extends StatelessWidget {
  const RidePanel({
    required this.child,
    this.highlighted = false,
    this.padding = const EdgeInsets.all(14),
    super.key,
  });

  final Widget child;
  final bool highlighted;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Material(
    color: highlighted
        ? Color.alphaBlend(dgeGold.withValues(alpha: .09), rideSurface(context))
        : rideSurface(context),
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(
        color: highlighted
            ? dgeGold.withValues(alpha: .65)
            : Theme.of(context).colorScheme.outlineVariant
                  .withValues(alpha: .48),
      ),
    ),
    child: Padding(padding: padding, child: child),
  );
}

class RideRouteSummary extends StatelessWidget {
  const RideRouteSummary({
    required this.pickup,
    required this.destination,
    super.key,
  });

  final String pickup;
  final String destination;

  @override
  Widget build(BuildContext context) => RidePanel(
    child: Column(
      children: [
        _stop(context, Icons.trip_origin, 'Pickup', pickup, dgeGold),
        const Divider(height: 20),
        _stop(
          context,
          Icons.location_on_outlined,
          'Destination',
          destination,
          Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ],
    ),
  );

  Widget _stop(
    BuildContext context,
    IconData icon,
    String title,
    String value,
    Color color,
  ) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 18, color: color),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.labelSmall),
            Text(value, style: Theme.of(context).textTheme.titleSmall),
          ],
        ),
      ),
    ],
  );
}

class RidePrimaryButton extends StatelessWidget {
  const RidePrimaryButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;

  @override
  Widget build(BuildContext context) => FilledButton(
    style: FilledButton.styleFrom(
      backgroundColor: dgeGold,
      disabledBackgroundColor: loading
          ? dgeGold
          : dgeGold.withValues(alpha: .35),
      foregroundColor: Colors.white,
      minimumSize: const Size(0, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    onPressed: loading ? null : onPressed,
    child: ButtonLoadingLabel(loading: loading, label: label, icon: icon),
  );
}

Widget rideBadge(BuildContext context, IconData icon, String label) =>
    Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          dgeGold.withValues(alpha: .14),
          rideSurface(context),
        ),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: dgeGold),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
        ],
      ),
    );

class RideFareOffer extends StatefulWidget {
  const RideFareOffer({
    this.initial,
    this.currentCents,
    this.isCounter = false,
    super.key,
  });

  final num? initial;
  final int? currentCents;
  final bool isCounter;

  @override
  State<RideFareOffer> createState() => _RideFareOfferState();
}

class _RideFareOfferState extends State<RideFareOffer> {
  late final _amount = TextEditingController(
    text: widget.currentCents == null
        ? null
        : (widget.currentCents! / 100).toStringAsFixed(2),
  );
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final amount = workspaceCents(_amount.text);
    if (amount == null) {
      setState(() => _error = 'Enter a valid fare above zero.');
      return;
    }
    Navigator.pop(context, amount);
  }

  @override
  Widget build(BuildContext context) {
    final initial = widget.initial;
    final suggestions = initial == null
        ? const <int>{}
        : {
            for (final multiplier in [.85, .95, 1.10])
              (initial * multiplier / 50).round() * 50,
          };
    return RideDrawer(
      title: 'Price Negotiation',
      subtitle: widget.isCounter
          ? 'Propose a fare to the passenger.'
          : 'Propose your preferred fare.',
      footer: RidePrimaryButton(
        label: widget.isCounter ? 'Send Counteroffer' : 'Use Fare Offer',
        icon: Icons.arrow_forward,
        onPressed: _save,
      ),
      children: [
        if (initial != null) ...[
          RidePanel(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(widget.isCounter ? 'Current fare' : 'Estimated fare'),
                Text(
                  rideMoney(initial),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        DgeInput(
          label: 'Your offer (NGN)',
          controller: _amount,
          currency: true,
          errorText: _error,
          onChanged: (_) => setState(() => _error = null),
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final amount in suggestions)
              if (amount > 0)
                ChoiceChip(
                  label: Text(rideMoney(amount)),
                  labelStyle: workspaceCents(_amount.text) == amount * 100
                      ? const TextStyle(color: Colors.white)
                      : null,
                  showCheckmark: false,
                  selected: workspaceCents(_amount.text) == amount * 100,
                  selectedColor: dgeGold,
                  backgroundColor: rideCanvas(context),
                  shape: const StadiumBorder(),
                  side: BorderSide.none,
                  onSelected: (_) => setState(() {
                    _amount.text = '$amount';
                    _error = null;
                  }),
                ),
          ],
        ),
        const SizedBox(height: 8),
        const RidePanel(
          highlighted: true,
          child: Text(
            'DGE Points may be deducted once both parties agree on the ride.',
          ),
        ),
        if (widget.currentCents != null)
          TextButton(
            onPressed: () => Navigator.pop(context, 0),
            child: const Text('Remove fare offer'),
          ),
      ],
    );
  }
}
