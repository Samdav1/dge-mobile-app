import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../../core/widgets/dge_drawer_handle.dart';
import '../../ecosystem/domain/ecosystem_repository.dart';
import '../../ecosystem/presentation/ecosystem_error_card.dart';
import '../data/workspace_api.dart';
import 'notification_feed.dart';
import 'rides_page.dart';
import 'settings_ui.dart';
import 'workspace_ui.dart';

class NotificationBell extends ConsumerWidget {
  const NotificationBell({required this.onPressed, super.key});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(
      notificationFeedProvider.select(
        (state) => state.isReloading
            ? 0
            : state.value?.where((item) => !item.read).length ?? 0,
      ),
    );
    return IconButton(
      tooltip: 'Notifications',
      onPressed: onPressed,
      icon: Semantics(
        label: count == 0 ? null : '$count unread notifications',
        child: Badge(
          isLabelVisible: count > 0,
          backgroundColor: Theme.of(context).colorScheme.error,
          textColor: Theme.of(context).colorScheme.onError,
          label: ExcludeSemantics(child: Text(count > 99 ? '99+' : '$count')),
          child: const Icon(Icons.notifications_outlined),
        ),
      ),
    );
  }
}

class NotificationCenter extends ConsumerStatefulWidget {
  const NotificationCenter({super.key});

  @override
  ConsumerState<NotificationCenter> createState() => _NotificationCenterState();
}

class _NotificationCenterState extends ConsumerState<NotificationCenter> {
  bool _unreadOnly = false;

  Future<void> _refresh() async {
    try {
      ref.invalidate(notificationFeedProvider);
      await ref.read(notificationFeedProvider.future);
    } on WorkspaceFailure {
      // The center shows the load or refresh error.
    }
  }

  Future<void> _open(AccountNotification item) async {
    final openRide = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: settingsSurface(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => _NotificationDetails(item: item),
    );
    if (mounted && openRide == true) {
      Navigator.of(
        context,
      ).push<void>(MaterialPageRoute<void>(builder: (_) => const RidesPage()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final feed = ref.watch(notificationFeedProvider);
    final all = feed.isReloading
        ? const <AccountNotification>[]
        : feed.value ?? const <AccountNotification>[];
    final unread = all.where((item) => !item.read).toList();
    final visible = _unreadOnly ? unread : all;
    return Scaffold(
      backgroundColor: settingsCanvas(context),
      appBar: DgeAppBar(
        title: 'Notifications',
        onBack: () => Navigator.maybePop(context),
        actions: [
          IconButton(
            tooltip: 'Refresh notifications',
            onPressed: feed.isLoading ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    selectedBackgroundColor: dgeGold,
                    selectedForegroundColor: Colors.white,
                  ),
                  segments: [
                    const ButtonSegment(value: false, label: Text('All')),
                    ButtonSegment(
                      value: true,
                      label: Text('Unread (${unread.length})'),
                    ),
                  ],
                  selected: {_unreadOnly},
                  onSelectionChanged: (value) =>
                      setState(() => _unreadOnly = value.single),
                ),
              ),
            ),
            SizedBox(
              height: 2,
              child: feed.isLoading && feed.hasValue
                  ? const LinearProgressIndicator(color: dgeGold)
                  : null,
            ),
            if (feed.hasError && feed.hasValue)
              const Padding(
                padding: EdgeInsets.all(10),
                child: Text(
                  'Could not refresh. Showing previously loaded notifications.',
                ),
              ),
            Expanded(
              child: feed.isLoading && (!feed.hasValue || feed.isReloading)
                  ? const Center(child: CircularProgressIndicator())
                  : feed.hasError && !feed.hasValue
                  ? WorkspaceError(feed.error!, _refresh)
                  : RefreshIndicator(
                      onRefresh: _refresh,
                      child: ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                        itemCount: visible.isEmpty ? 1 : visible.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          if (visible.isEmpty) {
                            return _EmptyNotifications(unreadOnly: _unreadOnly);
                          }
                          final item = visible[index];
                          return _NotificationRow(
                            item: item,
                            onTap: () => _open(item),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyNotifications extends StatelessWidget {
  const _EmptyNotifications({required this.unreadOnly});

  final bool unreadOnly;

  @override
  Widget build(BuildContext context) => SettingsCard(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Column(
        spacing: 10,
        children: [
          const Icon(
            Icons.notifications_none_rounded,
            size: 32,
            color: dgeGold,
          ),
          Text(unreadOnly ? 'You’re all caught up' : 'No notifications yet'),
        ],
      ),
    ),
  );
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({required this.item, required this.onTap});

  final AccountNotification item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (icon, label) = _notificationType(item.type);
    return Material(
      color: item.read
          ? settingsSurface(context)
          : Color.alphaBlend(
              dgeGold.withValues(alpha: .08),
              settingsSurface(context),
            ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: item.read
              ? settingsBorder(context)
              : dgeGold.withValues(alpha: .35),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        leading: _NotificationIcon(icon),
        title: Text(label, style: theme.textTheme.labelLarge),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(item.message, maxLines: 2, overflow: TextOverflow.ellipsis),
            Text(
              _notificationDate(context, item.createdAt),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
        trailing: item.read
            ? const Icon(Icons.chevron_right)
            : Semantics(
                label: 'Unread',
                child: const Icon(Icons.circle, size: 8, color: dgeGold),
              ),
      ),
    );
  }
}

class _NotificationIcon extends StatelessWidget {
  const _NotificationIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 42,
    height: 42,
    decoration: BoxDecoration(
      color: dgeGold.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Icon(icon, color: dgeGold, size: 22),
  );
}

class _NotificationDetails extends ConsumerStatefulWidget {
  const _NotificationDetails({required this.item});

  final AccountNotification item;

  @override
  ConsumerState<_NotificationDetails> createState() =>
      _NotificationDetailsState();
}

class _NotificationDetailsState extends ConsumerState<_NotificationDetails> {
  bool _marking = false;
  bool _deleting = false;
  String? _error;
  late final WorkspaceApi _api;

  @override
  void initState() {
    super.initState();
    _api = ref.read(workspaceApiProvider);
    if (!widget.item.read) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_markRead());
      });
    }
  }

  Future<void> _markRead() async {
    if (_marking ||
        _deleting ||
        !identical(_api, ref.read(workspaceApiProvider))) {
      return;
    }
    setState(() {
      _marking = true;
      _error = null;
    });
    try {
      await ref
          .read(notificationFeedProvider.notifier)
          .markRead(widget.item.id);
    } on WorkspaceFailure {
      if (mounted) {
        setState(() => _error = 'Could not mark this notification as read.');
      }
    } finally {
      if (mounted) setState(() => _marking = false);
    }
  }

  Future<void> _delete() async {
    if (_deleting || _marking) return;
    setState(() => _deleting = true);
    try {
      if (!await workspaceConfirm(
            context,
            'Delete notification?',
            'This notification will be removed.',
          ) ||
          !mounted ||
          !identical(_api, ref.read(workspaceApiProvider))) {
        return;
      }
      setState(() => _error = null);
      await ref.read(notificationFeedProvider.notifier).remove(widget.item.id);
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.pop(context, false);
      }
    } on WorkspaceFailure {
      if (mounted) {
        setState(() => _error = 'Could not delete this notification.');
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(workspaceApiProvider, (_, api) {
      if (identical(_api, api)) return;
      final route = ModalRoute.of<bool>(context);
      if (route != null && route.isActive) route.navigator?.removeRoute(route);
    });
    final item = widget.item;
    final current = ref
        .watch(notificationFeedProvider)
        .value
        ?.where((row) => row.id == item.id)
        .firstOrNull;
    final read = current?.read ?? item.read;
    final (icon, label) = _notificationType(item.type);
    final theme = Theme.of(context);
    final showRide = item.type.startsWith('ride_');
    return PopScope(
      canPop: !_deleting,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DgeDrawerHandle(
                label: 'Notification details drawer',
                enabled: !_deleting,
              ),
              Row(
                spacing: 12,
                children: [
                  _NotificationIcon(icon),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Notification Details',
                          style: theme.textTheme.titleLarge,
                        ),
                        Text(
                          _notificationDate(context, item.createdAt),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _deleting ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SettingsCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Text(label, style: theme.textTheme.titleSmall),
                    Text(item.message, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: EcosystemErrorCard(
                    failure: EcosystemFailure(error),
                    fallbackTitle: 'Notification update failed',
                  ),
                ),
              const SizedBox(height: 12),
              if (showRide)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: dgeGold,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _deleting
                      ? null
                      : () => Navigator.pop(context, true),
                  icon: const Icon(Icons.directions_car_outlined),
                  label: const Text('View Ride'),
                ),
              if (!read)
                TextButton(
                  onPressed: _marking || _deleting ? null : _markRead,
                  child: ButtonLoadingLabel(
                    label: 'Mark as read',
                    loading: _marking,
                    filled: false,
                  ),
                ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                onPressed: _deleting || _marking ? null : _delete,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete notification'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

(IconData, String) _notificationType(String type) => switch (type) {
  'offer_accepted' => (Icons.handshake_outlined, 'Offer accepted'),
  'offer_rejected' => (Icons.assignment_outlined, 'Offer declined'),
  'escrow_released' => (
    Icons.account_balance_wallet_outlined,
    'Payment released',
  ),
  'escrow_disputed' => (Icons.shield_outlined, 'Escrow update'),
  _ when type.startsWith('ride_') => (
    Icons.directions_car_outlined,
    'Ride update',
  ),
  _ => (Icons.notifications_outlined, 'Account update'),
};

String _notificationDate(BuildContext context, DateTime? date) {
  if (date == null) return 'Date unavailable';
  final local = date.toLocal();
  final format = MaterialLocalizations.of(context);
  return '${format.formatMediumDate(local)} · '
      '${format.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}
