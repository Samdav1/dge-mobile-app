import 'package:material_ui/material_ui.dart';

const dgeGold = Color(0xFFC69C2E);

class DgeAppBar extends StatelessWidget implements PreferredSizeWidget {
  const DgeAppBar({
    required this.title,
    this.onBack,
    this.actions = const [],
    super.key,
  });

  final String title;
  final VoidCallback? onBack;
  final List<Widget> actions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => AppBar(
    titleSpacing: onBack == null ? 16 : 0,
    leading: onBack == null ? null : BackButton(onPressed: onBack),
    backgroundColor: Theme.of(context).colorScheme.surface,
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
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
      ],
    ),
    actions: actions,
  );
}
