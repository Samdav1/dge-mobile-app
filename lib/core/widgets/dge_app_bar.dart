import 'package:material_ui/material_ui.dart';

const dgeGold = Color(0xFFC69C2E);

class DgeAppBar extends StatelessWidget implements PreferredSizeWidget {
  const DgeAppBar({
    required this.title,
    this.onBack,
    this.actions = const [],
    this.backgroundColor,
    this.bottomBorderColor,
    super.key,
  });

  final String title;
  final VoidCallback? onBack;
  final List<Widget> actions;
  final Color? backgroundColor;
  final Color? bottomBorderColor;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => AppBar(
    titleSpacing: onBack == null ? 16 : 0,
    leading: onBack == null ? null : BackButton(onPressed: onBack),
    backgroundColor: backgroundColor ?? Theme.of(context).colorScheme.surface,
    shape: bottomBorderColor == null
        ? null
        : Border(bottom: BorderSide(color: bottomBorderColor!)),
    surfaceTintColor: Colors.transparent,
    centerTitle: false,
    title: Row(
      children: [
        Image.asset(
          title.isEmpty
              ? 'assets/auth/dge-logo.png'
              : 'assets/auth/dge-mark.png',
          width: title.isEmpty ? 88 : 28,
          height: 28,
          semanticLabel: title.isEmpty ? 'DGE' : null,
          excludeFromSemantics: title.isNotEmpty,
        ),
        if (title.isNotEmpty) const SizedBox(width: 8),
        if (title.isNotEmpty)
          Flexible(
            child: Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
      ],
    ),
    actions: actions,
  );
}
