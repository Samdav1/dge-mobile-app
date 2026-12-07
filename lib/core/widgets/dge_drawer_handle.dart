import 'package:material_ui/material_ui.dart';

import 'dge_app_bar.dart';

class DgeDrawerHandle extends StatefulWidget {
  const DgeDrawerHandle({
    required this.label,
    required this.enabled,
    super.key,
  });

  final String label;
  final bool enabled;

  @override
  State<DgeDrawerHandle> createState() => _DgeDrawerHandleState();
}

class _DgeDrawerHandleState extends State<DgeDrawerHandle> {
  double _handleDragDistance = 0;

  @override
  Widget build(BuildContext context) => Center(
    child: Semantics(
      label: widget.label,
      onDismiss: !widget.enabled ? null : () => Navigator.maybePop(context),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: !widget.enabled
            ? null
            : (_) => _handleDragDistance = 0,
        onVerticalDragUpdate: !widget.enabled
            ? null
            : (details) => _handleDragDistance += details.delta.dy,
        onVerticalDragEnd: !widget.enabled
            ? null
            : (details) {
                if (_handleDragDistance >= 28 ||
                    (details.primaryVelocity ?? 0) >= 400) {
                  Navigator.maybePop(context);
                }
              },
        child: const SizedBox(
          width: 72,
          height: 30,
          child: Center(
            child: SizedBox(
              width: 36,
              height: 4,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: dgeGold,
                  shape: StadiumBorder(),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
