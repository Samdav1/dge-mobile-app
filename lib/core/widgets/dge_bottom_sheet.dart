import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_theme.dart';

/// Keeps the surface and content of modal drawers readable in either app theme.
Future<T?> showDgeBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isDismissible = true,
  bool enableDrag = true,
  bool showDragHandle = true,
  bool useRootNavigator = false,
}) => showModalBottomSheet<T>(
  context: context,
  backgroundColor: Colors.white,
  useSafeArea: true,
  isScrollControlled: true,
  useRootNavigator: useRootNavigator,
  showDragHandle: showDragHandle,
  isDismissible: isDismissible,
  enableDrag: enableDrag,
  builder: (_) => Theme(
    data: AppTheme.light,
    child: Builder(builder: builder),
  ),
);
