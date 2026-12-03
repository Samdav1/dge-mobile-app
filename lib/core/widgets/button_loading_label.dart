import 'package:material_ui/material_ui.dart';

import 'dge_app_bar.dart';

ButtonStyle? goldLoadingStyle({required bool loading}) =>
    loading ? FilledButton.styleFrom(disabledBackgroundColor: dgeGold) : null;

class ButtonLoadingLabel extends StatelessWidget {
  const ButtonLoadingLabel({
    required this.label,
    required this.loading,
    this.filled = true,
    this.icon,
    super.key,
  });

  final String label;
  final bool loading;
  final bool filled;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => IndexedStack(
    index: loading ? 1 : 0,
    alignment: Alignment.center,
    children: [
      if (icon case final symbol?)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(symbol, size: 18),
            const SizedBox(width: 8),
            Flexible(child: Text(label)),
          ],
        )
      else
        Text(label),
      if (loading)
        TickerMode(
          enabled: ModalRoute.isCurrentOf(context) != false,
          child: SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: filled
                  ? Colors.white
                  : Theme.of(context).colorScheme.primary,
              semanticsLabel: 'Loading $label',
            ),
          ),
        ),
    ],
  );
}
