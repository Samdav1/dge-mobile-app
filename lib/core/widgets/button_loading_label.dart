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
    this.spinnerColor,
    this.maxLines,
    super.key,
  });

  final String label;
  final bool loading;
  final bool filled;
  final IconData? icon;
  final Color? spinnerColor;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
    return IndexedStack(
      index: loading ? 1 : 0,
      alignment: Alignment.center,
      children: [
        if (icon case final symbol?)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(symbol, size: 18),
              const SizedBox(width: 8),
              Flexible(child: text),
            ],
          )
        else
          text,
        if (loading)
          TickerMode(
            enabled: ModalRoute.isCurrentOf(context) != false,
            child: SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color:
                    spinnerColor ??
                    (filled
                        ? Colors.white
                        : Theme.of(context).colorScheme.primary),
                semanticsLabel: 'Loading $label',
              ),
            ),
          ),
      ],
    );
  }
}
