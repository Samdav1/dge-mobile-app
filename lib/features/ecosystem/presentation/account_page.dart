import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../workspace/data/workspace_api.dart';
import '../../workspace/presentation/profile_page.dart';
import '../../workspace/presentation/support_page.dart';
import '../../workspace/presentation/workspace_ui.dart';
import 'ecosystem_providers.dart';

final FutureProvider<WorkspaceRow?> _accountMember = FutureProvider.autoDispose(
  (ref) => ref.watch(workspaceApiProvider).read('users/me'),
  retry: (_, _) => null,
);

final FutureProvider<String> _appVersion = FutureProvider.autoDispose(
  (_) async => (await PackageInfo.fromPlatform()).version,
  retry: (_, _) => null,
);

class AccountPage extends ConsumerWidget {
  const AccountPage({
    required this.navigation,
    required this.onNegotiations,
    required this.onBookRide,
    required this.onNotifications,
    required this.onEscrow,
    required this.onPoints,
    super.key,
  });

  final Widget navigation;
  final VoidCallback onNegotiations;
  final VoidCallback onBookRide;
  final VoidCallback onNotifications;
  final VoidCallback onEscrow;
  final VoidCallback onPoints;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(authControllerProvider);
    final member = ref.watch(_accountMember).value;
    final version = ref.watch(_appVersion).value;
    final activeHolds = ref
        .watch(jobContractsProvider)
        .value
        ?.where((contract) => contract.status == 'held')
        .length;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final muted = dark ? const Color(0xFFB6B6BE) : const Color(0xFF6B7280);
    final border = dark ? const Color(0xFF383838) : const Color(0xFFECE8E1);
    final divider = dark ? border : const Color(0xFFF1EFEA);
    final surface = dark ? const Color(0xFF1D1D1D) : Colors.white;
    final red = dark ? const Color(0xFFFF9F9F) : const Color(0xFFDC2626);
    final redSurface = dark ? const Color(0xFF342024) : const Color(0xFFFEF2F2);
    final redBorder = dark ? const Color(0xFF68343A) : const Color(0xFFFECACA);
    final navigator = Navigator.of(context);

    return Scaffold(
      backgroundColor: dark ? const Color(0xFF121212) : const Color(0xFFF8F7F4),
      appBar: DgeAppBar(
        title: 'Account',
        onBack: navigator.maybePop,
        backgroundColor: surface,
        bottomBorderColor: border,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          _AccountSurface(
            surface: surface,
            border: border,
            child: _AccountSummary(member: member, muted: muted),
          ),
          const SizedBox(height: 20),
          _AccountSectionLabel('Transactions & Deals', color: muted),
          _AccountSurface(
            surface: surface,
            border: border,
            child: Column(
              children: [
                _AccountMenuItem(
                  icon: Icons.shield_outlined,
                  title: 'Escrow',
                  subtitle: 'Held funds, releases & disputes',
                  onTap: onEscrow,
                  highlighted: true,
                  detail: activeHolds != null && activeHolds > 0
                      ? _AccountPill(
                          label: '$activeHolds Active',
                          fill: dark
                              ? const Color(0xFF392F18)
                              : const Color(0xFFFDF6E3),
                          color: dark
                              ? const Color(0xFFF3D786)
                              : const Color(0xFF76570D),
                        )
                      : null,
                ),
                Divider(height: 1, thickness: 1, indent: 60, color: divider),
                _AccountMenuItem(
                  icon: Icons.toll_outlined,
                  title: 'DGE Points',
                  subtitle: 'Balance, purchases & history',
                  onTap: onPoints,
                  highlighted: true,
                ),
                Divider(height: 1, thickness: 1, indent: 60, color: divider),
                _AccountMenuItem(
                  icon: Icons.handshake_outlined,
                  title: 'Negotiations',
                  subtitle: 'Active bids & counter-offers',
                  onTap: onNegotiations,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _AccountSectionLabel('Account & Help', color: muted),
          _AccountSurface(
            surface: surface,
            border: border,
            child: Column(
              children: [
                _AccountMenuItem(
                  icon: Icons.manage_accounts_outlined,
                  title: 'Profile & Settings',
                  subtitle: 'Personal info, security & notifications',
                  onTap: () => navigator.push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => WorkspaceProfile(
                        navigation: navigation,
                        onBookRide: onBookRide,
                        onNotifications: onNotifications,
                      ),
                    ),
                  ),
                ),
                Divider(height: 1, thickness: 1, indent: 60, color: divider),
                _AccountMenuItem(
                  icon: Icons.support_agent_outlined,
                  title: 'Support',
                  subtitle: 'Help center & dispute assistance',
                  onTap: () => navigator.push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => WorkspaceSupport(
                        navigation: navigation,
                        onBookRide: onBookRide,
                        onNotifications: onNotifications,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: redSurface,
              foregroundColor: red,
              disabledBackgroundColor: redSurface,
              disabledForegroundColor: red,
              minimumSize: const Size(0, 48),
              side: BorderSide(color: redBorder),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: state.isSubmitting
                ? null
                : () async {
                    await ref.read(authControllerProvider.notifier).logout();
                    if (context.mounted &&
                        ref.read(authControllerProvider).session == null) {
                      navigator.popUntil((route) => route.isFirst);
                    }
                  },
            child: ButtonLoadingLabel(
              loading: state.isSubmitting,
              label: 'Sign out',
              icon: Icons.logout_rounded,
              spinnerColor: red,
            ),
          ),
          if (state.message case final message?)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Semantics(liveRegion: true, child: Text(message)),
            ),
          if (version != null && version.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                'Version $version',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
        ],
      ),
    );
  }
}

class _AccountSurface extends StatelessWidget {
  const _AccountSurface({
    required this.surface,
    required this.border,
    required this.child,
  });

  final Color surface;
  final Color border;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: surface,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: border),
    ),
    child: child,
  );
}

class _AccountSectionLabel extends StatelessWidget {
  const _AccountSectionLabel(this.label, {required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(start: 2, bottom: 8),
    child: Text(
      label.toUpperCase(),
      semanticsLabel: label,
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(fontSize: 11, color: color, letterSpacing: .65),
    ),
  );
}

class _AccountSummary extends StatelessWidget {
  const _AccountSummary({required this.member, required this.muted});

  final WorkspaceRow? member;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final name = field(member, 'display_name') ?? field(member, 'username');
    final email = field(member, 'email');
    final verified = member?['email_verified'] == true;
    final active = field(member, 'status') == 'active';
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        spacing: 12,
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: dark
                ? const Color(0xFF392F18)
                : const Color(0xFFFDF6E3),
            foregroundColor: dark
                ? const Color(0xFFF3D786)
                : const Color(0xFF76570D),
            child: name == null
                ? const Icon(Icons.person_outline)
                : Text(
                    name.trimLeft().characters.take(1).toString().toUpperCase(),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      name ?? 'Your account',
                      style: theme.textTheme.titleMedium,
                    ),
                    if (verified || active)
                      _AccountPill(
                        label: verified ? 'Verified' : 'Active',
                        icon: verified ? Icons.verified_outlined : Icons.circle,
                        fill: dark
                            ? const Color(0xFF19352D)
                            : const Color(0xFFECFDF5),
                        color: dark
                            ? const Color(0xFF86E6BB)
                            : const Color(0xFF047857),
                      ),
                  ],
                ),
                if (email != null)
                  Text(
                    email,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountPill extends StatelessWidget {
  const _AccountPill({
    required this.label,
    required this.fill,
    required this.color,
    this.icon,
  });

  final String label;
  final Color fill;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(color: fill, shape: const StadiumBorder()),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          if (icon case final symbol?)
            Icon(symbol, size: symbol == Icons.circle ? 6 : 13, color: color),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: color),
          ),
        ],
      ),
    ),
  );
}

class _AccountMenuItem extends StatelessWidget {
  const _AccountMenuItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.highlighted = false,
    this.detail,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool highlighted;
  final Widget? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final muted = dark ? const Color(0xFFB6B6BE) : const Color(0xFF6B7280);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: highlighted
              ? (dark ? const Color(0xFF392F18) : const Color(0xFFFDF6E3))
              : (dark ? const Color(0xFF302C27) : const Color(0xFFF5F2ED)),
        ),
        child: Icon(icon, size: 19, color: highlighted ? dgeGold : muted),
      ),
      title: Text(title, style: theme.textTheme.titleSmall),
      subtitle: Text(
        subtitle,
        style: theme.textTheme.bodySmall?.copyWith(color: muted),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          ?detail,
          Icon(Icons.chevron_right_rounded, color: muted, size: 20),
        ],
      ),
      onTap: onTap,
    );
  }
}
