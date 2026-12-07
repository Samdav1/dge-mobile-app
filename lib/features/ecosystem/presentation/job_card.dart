import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_app_bar.dart';

class JobCardSurface extends StatelessWidget {
  const JobCardSurface({required this.child, this.onTap, super.key});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(16);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? .20 : .04),
              offset: const Offset(0, 4),
              blurRadius: 14,
            ),
          ],
        ),
        child: Card(
          margin: EdgeInsets.zero,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          color: dark ? const Color(0xFF242424) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: dark ? const Color(0xFF414141) : const Color(0xFFECE8E1),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(padding: const EdgeInsets.all(16), child: child),
          ),
        ),
      ),
    );
  }
}

class JobCardHeading extends StatelessWidget {
  const JobCardHeading({required this.title, required this.amount, super.key});

  final String title;
  final String amount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleStyle = theme.textTheme.titleMedium?.copyWith(
      color: theme.brightness == Brightness.dark
          ? Colors.white
          : const Color(0xFF18181B),
      fontWeight: FontWeight.w700,
    );
    return Row(
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 3, child: Text(title, style: titleStyle)),
        Flexible(
          flex: 2,
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Text(amount, textAlign: TextAlign.end, style: titleStyle),
          ),
        ),
      ],
    );
  }
}

class JobCardStatus extends StatelessWidget {
  const JobCardStatus({required this.label, required this.icon, super.key});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final ink = dark ? const Color(0xFFF3D786) : const Color(0xFF76570D);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: dgeGold.withValues(alpha: dark ? .20 : .16),
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            Icon(icon, size: 13, color: ink),
            Flexible(
              child: Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(color: ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class JobCardMetadata extends StatelessWidget {
  const JobCardMetadata({
    required this.name,
    required this.role,
    required this.date,
    this.solidGoldAvatar = false,
    super.key,
  });

  final String? name;
  final String role;
  final String? date;
  final bool solidGoldAvatar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.brightness == Brightness.dark
        ? const Color(0xFFB5B5BD)
        : const Color(0xFF6B7280);
    final person = name?.trim();
    return Row(
      spacing: 8,
      children: [
        if (person != null && person.isNotEmpty)
          CircleAvatar(
            radius: 15,
            backgroundColor: solidGoldAvatar
                ? dgeGold
                : dgeGold.withValues(alpha: .15),
            foregroundColor: solidGoldAvatar
                ? Colors.white
                : theme.brightness == Brightness.dark
                ? const Color(0xFFF3D786)
                : const Color(0xFF76570D),
            child: Text(person.characters.first.toUpperCase()),
          ),
        if (person != null && person.isNotEmpty)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  person,
                  style: theme.textTheme.labelLarge,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  role,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
        if (date case final timestamp?)
          Flexible(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  Icon(Icons.schedule_outlined, size: 14, color: muted),
                  Flexible(
                    child: Text(
                      timestamp,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class JobCardNote extends StatelessWidget {
  const JobCardNote({required this.text, this.maxLines = 2, super.key});

  final String text;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(9),
    child: ColoredBox(
      color: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF313131)
          : const Color(0xFFF7F5F0),
      child: Stack(
        children: [
          const PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: 3,
            child: ColoredBox(color: dgeGold),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Text(
              text,
              maxLines: maxLines,
              overflow: maxLines == null ? null : TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    ),
  );
}
