import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_app_bar.dart';

bool settingsDark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

Color settingsCanvas(BuildContext context) =>
    settingsDark(context) ? const Color(0xFF101010) : const Color(0xFFF4F5F7);

Color settingsSurface(BuildContext context) =>
    settingsDark(context) ? const Color(0xFF1C1C1C) : Colors.white;

Color settingsBorder(BuildContext context) =>
    settingsDark(context) ? const Color(0xFF373737) : const Color(0xFFE7EAF0);

InputDecoration settingsField(
  BuildContext context,
  String hint, {
  Widget? icon,
}) {
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: settingsBorder(context)),
  );
  return InputDecoration(
    hintText: hint,
    suffixIcon: icon,
    isDense: true,
    filled: true,
    fillColor: settingsCanvas(context),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
    border: border,
    enabledBorder: border,
    focusedBorder: border.copyWith(
      borderSide: const BorderSide(color: dgeGold),
    ),
  );
}

class SettingsCard extends StatelessWidget {
  const SettingsCard({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: settingsSurface(context),
    shape: RoundedRectangleBorder(
      side: BorderSide(color: settingsBorder(context)),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Padding(padding: const EdgeInsets.all(14), child: child),
  );
}

class SettingsSectionHeading extends StatelessWidget {
  const SettingsSectionHeading(
    this.icon,
    this.title,
    this.subtitle, {
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      spacing: 10,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: dgeGold.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: dgeGold, size: 20),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleSmall),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class SettingsFooter extends StatelessWidget {
  const SettingsFooter({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: settingsSurface(context),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: SizedBox(width: double.infinity, child: child),
      ),
    ),
  );
}

ButtonStyle settingsGoldButton({bool busy = false}) => FilledButton.styleFrom(
  foregroundColor: Colors.white,
  backgroundColor: dgeGold,
  disabledBackgroundColor: busy ? dgeGold : null,
  minimumSize: const Size(0, 46),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
);

class SettingsScaffold extends StatelessWidget {
  const SettingsScaffold({
    required this.title,
    required this.body,
    this.navigation,
    this.onBookRide,
    this.onNotifications,
    super.key,
  });

  final String title;
  final Widget body;
  final Widget? navigation;
  final VoidCallback? onBookRide;
  final VoidCallback? onNotifications;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: settingsCanvas(context),
    appBar: onBookRide == null
        ? DgeAppBar(title: title, backgroundColor: settingsCanvas(context))
        : AppBar(
            backgroundColor: settingsCanvas(context),
            surfaceTintColor: Colors.transparent,
            centerTitle: true,
            title: FilledButton.icon(
              onPressed: onBookRide,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF15171B),
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 36),
              ),
              icon: const Icon(
                Icons.local_taxi_outlined,
                color: dgeGold,
                size: 16,
              ),
              label: const Text('Book ride'),
            ),
            actions: [
              if (onNotifications != null)
                IconButton(
                  tooltip: 'Notifications',
                  icon: const Icon(Icons.notifications_outlined),
                  onPressed: onNotifications,
                ),
            ],
          ),
    body: body,
    bottomNavigationBar: navigation,
  );
}
