import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/dge_bottom_sheet.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../../core/widgets/dge_drawer_handle.dart';
import '../../../core/widgets/button_loading_label.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../workspace/data/workspace_api.dart';
import '../../workspace/presentation/inbox_page.dart';
import '../../workspace/presentation/workspace_ui.dart';
import '../domain/ecosystem_repository.dart';
import 'ecosystem_providers.dart';
import 'job_card.dart';

final Color _escrowGoldTint = Color.alphaBlend(
  dgeGold.withValues(alpha: .12),
  Colors.white,
);
final Color _escrowGoldBorder = Color.alphaBlend(
  dgeGold.withValues(alpha: .30),
  Colors.white,
);
final Color _escrowGoldInk = Color.alphaBlend(
  dgeGold.withValues(alpha: .62),
  Colors.black,
);
final Color _escrowGoldOnDark = Color.alphaBlend(
  dgeGold.withValues(alpha: .66),
  Colors.white,
);

class JobContractsList extends ConsumerWidget {
  const JobContractsList({
    this.openAcceptedRequests,
    this.showSubmissions = false,
    this.escrowHub = false,
    super.key,
  });

  final VoidCallback? openAcceptedRequests;
  final bool showSubmissions;
  final bool escrowHub;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (escrowHub) return const _EscrowContractsHub();
    return ref
        .watch(jobContractsProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) =>
              _Failure(error, () => ref.invalidate(jobContractsProvider)),
          data: (items) {
            final rows = <({JobContract job, JobSubmission? submission})>[
              for (final job in items)
                if (showSubmissions)
                  for (final submission in job.submissions)
                    (job: job, submission: submission)
                else if (openAcceptedRequests == null ||
                    job.status == 'held' ||
                    job.status == 'disputed')
                  (job: job, submission: null),
            ];
            if (showSubmissions) {
              rows.sort(
                (a, b) =>
                    b.submission!.createdAt.compareTo(a.submission!.createdAt),
              );
            }
            return RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(jobContractsProvider);
                try {
                  await ref.read(jobContractsProvider.future);
                } on EcosystemFailure {
                  // The list displays the retry action.
                }
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  if (openAcceptedRequests != null)
                    ListTile(
                      title: const Text('Accepted service requests'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: openAcceptedRequests,
                    ),
                  if (rows.isEmpty)
                    Text(
                      showSubmissions
                          ? 'No work submissions yet.'
                          : 'No escrow-backed jobs yet.',
                    ),
                  for (final row in rows)
                    _JobContractCard(job: row.job, submission: row.submission),
                ],
              ),
            );
          },
        );
  }
}

class _EscrowContractsHub extends ConsumerStatefulWidget {
  const _EscrowContractsHub();

  @override
  ConsumerState<_EscrowContractsHub> createState() =>
      _EscrowContractsHubState();
}

class _EscrowContractsHubState extends ConsumerState<_EscrowContractsHub> {
  static const _filters = {
    'all': 'All Contracts',
    'held': 'Held',
    'released': 'Released',
    'refunded': 'Refunded',
    'disputed': 'Disputed',
  };
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final viewer = ref.watch(currentUserIdProvider).value;
    final theme = Theme.of(context);
    return ref
        .watch(jobContractsProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) =>
              _Failure(error, () => ref.invalidate(jobContractsProvider)),
          data: (items) {
            final visible = items.where(
              (job) => _filter == 'all' || job.status == _filter,
            );
            final held = items.where((job) => job.status == 'held');
            final counts = <String, int>{'all': items.length};
            for (final job in items) {
              counts.update(
                job.status,
                (count) => count + 1,
                ifAbsent: () => 1,
              );
            }
            final totals = <String, int>{};
            for (final job in held) {
              totals.update(
                job.currency ?? 'NGN',
                (value) => value + job.amountCents,
                ifAbsent: () => job.amountCents,
              );
            }
            return RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(jobContractsProvider);
                try {
                  await ref.read(jobContractsProvider.future);
                } on EcosystemFailure {
                  // The hub displays the retry state.
                }
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  _EscrowBalanceBanner(
                    totals: totals,
                    activeCount: counts['held'] ?? 0,
                  ),
                  const SizedBox(height: 14),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 8,
                      children: [
                        for (final MapEntry(key: filter, value: label)
                            in _filters.entries)
                          _EscrowFilterChip(
                            label: label,
                            count: counts[filter] ?? 0,
                            selected: _filter == filter,
                            onSelected: () => setState(() => _filter = filter),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (visible.isEmpty)
                    JobCardSurface(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Column(
                          spacing: 8,
                          children: [
                            const _EscrowIcon(),
                            Text(
                              'No Escrow Contracts Found',
                              style: theme.textTheme.titleMedium,
                            ),
                            Text(
                              _filter == 'all'
                                  ? 'Your escrow contracts will appear here.'
                                  : 'No $_filter contracts in this view.',
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  for (final job in visible)
                    _EscrowHubCard(
                      job: job,
                      viewer: viewer,
                      onOpen: () async {
                        final openDetails = await _openDrawer<bool>(
                          context,
                          _EscrowOverview(job: job),
                          review: true,
                        );
                        if (!context.mounted || openDetails != true) return;
                        await _openDrawer<void>(
                          context,
                          _ContractDrawer(id: job.id, escrowDetails: true),
                          review: true,
                        );
                      },
                    ),
                ],
              ),
            );
          },
        );
  }
}

({String role, String otherRole, String? name, String? id})? _escrowParty(
  JobContract job,
  String? viewer,
) {
  if (viewer == null) return null;
  if (viewer == job.payerId) {
    return (
      role: 'Client',
      otherRole: 'Provider',
      name: job.provider,
      id: job.payeeId,
    );
  }
  if (viewer == job.payeeId) {
    return (
      role: 'Provider',
      otherRole: 'Client',
      name: job.payerName,
      id: job.payerId,
    );
  }
  return null;
}

class _EscrowBalanceBanner extends StatelessWidget {
  const _EscrowBalanceBanner({required this.totals, required this.activeCount});

  final Map<String, int> totals;
  final int activeCount;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final balances = totals.isEmpty ? const {'NGN': 0} : totals;
    final contractLabel = activeCount == 1 ? 'Contract' : 'Contracts';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFF1C1B18),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: dgeGold.withValues(alpha: .32)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 7,
          children: [
            Row(
              spacing: 6,
              children: [
                Expanded(
                  child: Text(
                    'TOTAL HELD IN ESCROW',
                    style: text.labelSmall?.copyWith(
                      color: dgeGold,
                      fontSize: 11,
                      letterSpacing: .55,
                    ),
                  ),
                ),
                Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: Colors.white.withValues(alpha: .10),
                        shape: const StadiumBorder(),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        child: Text(
                          '$activeCount Active $contractLabel',
                          textAlign: TextAlign.center,
                          style: text.labelSmall?.copyWith(color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            for (final MapEntry(key: currency, value: total)
                in balances.entries)
              FittedBox(
                alignment: AlignmentDirectional.centerStart,
                fit: BoxFit.scaleDown,
                child: Text(
                  _money(context, total, currency),
                  style: text.headlineSmall?.copyWith(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            Text(
              'Protected by DGE Smart Escrow',
              style: text.bodySmall?.copyWith(
                color: const Color(0xFFD3CDC1),
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EscrowFilterChip extends StatelessWidget {
  const _EscrowFilterChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final ink = selected || dark ? Colors.white : const Color(0xFF18181B);
    final fill = dark ? const Color(0xFF302D27) : const Color(0xFFEFECE6);
    return ChoiceChip(
      selected: selected,
      selectedColor: dgeGold,
      backgroundColor: fill,
      side: BorderSide.none,
      showCheckmark: false,
      shape: const StadiumBorder(),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      labelPadding: EdgeInsets.zero,
      label: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(color: ink),
            ),
            DecoratedBox(
              decoration: ShapeDecoration(
                color: (selected ? Colors.white : ink).withValues(alpha: .12),
                shape: const StadiumBorder(),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                child: Text(
                  '$count',
                  style: theme.textTheme.labelSmall?.copyWith(color: ink),
                ),
              ),
            ),
          ],
        ),
      ),
      onSelected: (_) => onSelected(),
    );
  }
}

class _EscrowIcon extends StatelessWidget {
  const _EscrowIcon();

  @override
  Widget build(BuildContext context) => Container(
    width: 42,
    height: 42,
    decoration: BoxDecoration(
      color: dgeGold.withValues(alpha: .15),
      borderRadius: BorderRadius.circular(12),
    ),
    child: const Icon(Icons.shield_outlined, color: dgeGold, size: 22),
  );
}

class _EscrowHubCard extends StatelessWidget {
  const _EscrowHubCard({
    required this.job,
    required this.viewer,
    required this.onOpen,
  });

  final JobContract job;
  final String? viewer;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final party = _escrowParty(job, viewer);
    final dark = theme.brightness == Brightness.dark;
    final otherName = party?.name;
    final role = party?.role;
    final partyLabel = otherName ?? party?.otherRole;
    final darkGold = dark ? _escrowGoldOnDark : _escrowGoldInk;
    final softGold = dark ? dgeGold.withValues(alpha: .16) : _escrowGoldTint;
    return JobCardSurface(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          LayoutBuilder(
            builder: (context, constraints) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: softGold,
                  foregroundColor: darkGold,
                  child: otherName == null
                      ? const Icon(Icons.person_outline, size: 18)
                      : Text(
                          (otherName.trimLeft().characters.firstOrNull ?? '?')
                              .toUpperCase(),
                        ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Text(job.title, style: theme.textTheme.titleMedium),
                      if (role != null)
                        Text(
                          '$partyLabel • $role',
                          semanticsLabel: '$partyLabel, your role is $role',
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * .55,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.topEnd,
                    child: job.status == 'held'
                        ? const JobCardStatus(
                            label: 'Held in Escrow',
                            icon: Icons.lock_outline,
                          )
                        : _EscrowStatus(status: job.status, compact: true),
                  ),
                ),
              ],
            ),
          ),
          if (job.status == 'held' && job.submissions.isNotEmpty)
            Row(
              spacing: 6,
              children: [
                Icon(Icons.task_alt_outlined, color: darkGold, size: 15),
                Flexible(
                  child: Text(
                    'Work submitted',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: darkGold,
                    ),
                  ),
                ),
              ],
            ),
          const Divider(height: 1),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text('Total price', style: theme.textTheme.labelSmall),
                    Text(
                      _amount(context, job),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FilledButton.icon(
                    onPressed: onOpen,
                    style: FilledButton.styleFrom(
                      foregroundColor: darkGold,
                      backgroundColor: softGold,
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      textStyle: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.arrow_forward_rounded, size: 15),
                    label: const Text('View Contract'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> _openEscrowConversation(
  BuildContext context,
  WidgetRef ref,
  JobContract job,
  String id,
  String title,
) async {
  final api = ref.read(workspaceApiProvider);
  final row = await api.write(
    'conversations/create_conversations',
    data: {
      'type': 'private',
      'recipient_id': id,
      'title': title,
      'metadataInfo': {'escrow_id': job.id, 'contract_title': job.title},
    },
  );
  if (!context.mounted || !identical(api, ref.read(workspaceApiProvider))) {
    return;
  }
  final chatId = field(row, 'id');
  if (chatId == null) {
    throw const WorkspaceFailure('Could not open the conversation.');
  }
  await WorkspaceConversation.open(
    context,
    id: chatId,
    title: title,
    metadata: {'contract_title': job.title},
    showPartnerName: true,
    listenForUpdates: true,
  );
}

class _EscrowOverview extends ConsumerStatefulWidget {
  const _EscrowOverview({required this.job});
  final JobContract job;

  @override
  ConsumerState<_EscrowOverview> createState() => _EscrowOverviewState();
}

class _EscrowOverviewState extends ConsumerState<_EscrowOverview> {
  bool _openingChat = false;
  String? _error;

  Future<void> _message(JobContract job, String id, String title) async {
    if (_openingChat) return;
    setState(() {
      _openingChat = true;
      _error = null;
    });
    try {
      await _openEscrowConversation(context, ref, job, id, title);
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _openingChat = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final job =
        ref.watch(jobContractProvider(widget.job.id)).value ?? widget.job;
    final party = _escrowParty(job, ref.watch(currentUserIdProvider).value);
    final payment = switch (job.paymentMethod) {
      'platform' => 'Platform Escrow Vault',
      'cash' => 'Offline cash',
      final String value => _status(value),
      null => 'Unavailable',
    };
    final status = job.status == 'held' && job.submissions.isNotEmpty
        ? 'Work submitted · Awaiting approval'
        : _status(job.status);
    final theme = Theme.of(context);
    const charcoal = Color(0xFF18181B);
    const muted = Color(0xFF6B7280);
    final actionShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    final actionText = theme.textTheme.labelLarge?.copyWith(
      fontWeight: FontWeight.w600,
    );
    final chatLabel = party?.name ?? party?.otherRole;
    final chatId = party?.id;
    return _Drawer(
      title: 'Contract Summary',
      reviewHandle: true,
      children: [
        _ReviewSurface(
          color: const Color(0xFFF8F7F4),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(
                          'ESCROW AMOUNT',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: muted,
                            letterSpacing: .6,
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            _amount(context, job),
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              color: charcoal,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    flex: 2,
                    child: job.status == 'held'
                        ? const JobCardStatus(
                            label: 'Held in Escrow',
                            icon: Icons.lock_outline,
                          )
                        : _EscrowStatus(status: job.status, compact: true),
                  ),
                ],
              ),
              const Divider(height: 1, color: Color(0xFFECE8E1)),
              if (party != null)
                Row(
                  spacing: 9,
                  children: [
                    CircleAvatar(
                      radius: 16,
                      backgroundColor: _escrowGoldTint,
                      foregroundColor: _escrowGoldInk,
                      child: Text(
                        ((party.name ?? party.otherRole)
                                    .characters
                                    .firstOrNull ??
                                '?')
                            .toUpperCase(),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (party.name case final name?)
                            Text(name, style: theme.textTheme.titleSmall),
                          Text(
                            party.otherRole,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              _ReviewMetadata(
                label: 'Payment method',
                value: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    if (job.paymentMethod == 'platform')
                      const Icon(
                        Icons.shield_outlined,
                        color: charcoal,
                        size: 15,
                      ),
                    Flexible(
                      child: Text(
                        payment,
                        textAlign: TextAlign.end,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: charcoal,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: _escrowGoldTint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  child: Row(
                    spacing: 7,
                    children: [
                      const Icon(Icons.circle, color: dgeGold, size: 7),
                      Expanded(
                        child: Text(
                          status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: _escrowGoldInk,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_error case final message?)
          Semantics(liveRegion: true, child: Text(message)),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: FilledButton(
                onPressed: _openingChat
                    ? null
                    : () => Navigator.pop(context, true),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFF3F1EC),
                  foregroundColor: charcoal,
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  shape: actionShape,
                  textStyle: actionText,
                ),
                child: const Text(
                  'Job Details',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (chatId != null)
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: dgeGold,
                    disabledBackgroundColor: dgeGold,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    shape: actionShape,
                    textStyle: actionText,
                  ),
                  onPressed: _openingChat
                      ? null
                      : () => _message(job, chatId, chatLabel ?? 'Messages'),
                  child: ButtonLoadingLabel(
                    label: 'Message',
                    icon: Icons.chat_bubble_outline,
                    loading: _openingChat,
                    maxLines: 1,
                  ),
                ),
              ),
          ],
        ),
        if (job.paymentMethod == 'platform')
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 6,
              children: [
                Icon(Icons.lock_outline, color: muted, size: 14),
                Flexible(
                  child: Text(
                    'DGE Smart Escrow Guarantee',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _JobContractCard extends StatelessWidget {
  const _JobContractCard({required this.job, this.submission});

  final JobContract job;
  final JobSubmission? submission;

  @override
  Widget build(BuildContext context) {
    final note = submission == null ? job.description : submission?.text;
    return JobCardSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 7,
            children: [
              JobCardHeading(title: job.title, amount: _amount(context, job)),
              if (job.status == 'held')
                const JobCardStatus(
                  label: 'Held in Escrow',
                  icon: Icons.lock_outline,
                )
              else
                _EscrowStatus(status: job.status),
            ],
          ),
          JobCardMetadata(
            name: job.provider,
            role: 'Provider',
            date: _timestamp(context, submission?.createdAt ?? job.createdAt),
          ),
          if (note != null && note.trim().isNotEmpty) JobCardNote(text: note),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: dgeGold,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => _openDrawer<void>(
              context,
              _ContractDrawer(id: job.id, submissionId: submission?.id),
              review: true,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Flexible(
                  child: Text(
                    submission == null
                        ? 'Workstream & Details'
                        : 'View Submission',
                  ),
                ),
                const Icon(Icons.arrow_forward_rounded, size: 17),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<T?> _openDrawer<T>(
  BuildContext context,
  Widget child, {
  bool review = false,
}) => showDgeBottomSheet<T>(
  context: context,
  isDismissible: !review,
  enableDrag: !review,
  showDragHandle: !review,
  builder: (_) => child,
);

Future<void> openJobContractDetails(BuildContext context, String id) =>
    _openDrawer<void>(context, _ContractDrawer(id: id), review: true);

class _ContractDrawer extends ConsumerStatefulWidget {
  const _ContractDrawer({
    required this.id,
    this.submissionId,
    this.escrowDetails = false,
  });

  final String id;
  final String? submissionId;
  final bool escrowDetails;

  @override
  ConsumerState<_ContractDrawer> createState() => _ContractDrawerState();
}

class _ContractDrawerState extends ConsumerState<_ContractDrawer> {
  bool _busy = false;
  bool _openingProviderChat = false;

  Future<void> _messageProvider(JobContract job, String id) async {
    if (_openingProviderChat) return;
    setState(() => _openingProviderChat = true);
    try {
      await _openEscrowConversation(
        context,
        ref,
        job,
        id,
        job.provider ?? 'Service Provider',
      );
    } on WorkspaceFailure catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _openingProviderChat = false);
    }
  }

  String? _message;
  bool _releaseRequested = false;
  EscrowAction? _footerAction;

  Future<bool> _act(
    BuildContext source,
    EscrowAction action, {
    String? submissionId,
  }) async {
    if (_busy) return false;
    final preview = ref.read(jobContractProvider(widget.id)).value;
    if (action == EscrowAction.release && preview == null) return false;
    final confirmed = await _openDrawer<bool>(
      source,
      action == EscrowAction.release
          ? _ReleaseConfirmation(job: preview!)
          : Builder(
              builder: (context) => _Drawer(
                title: _actionLabel(action),
                children: [
                  Text(
                    action == EscrowAction.dispute
                        ? 'Open a dispute for this escrow?'
                        : 'Send a refund request for this escrow?',
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Confirm'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ),
    );
    if (!mounted || !source.mounted || confirmed != true || _busy) return false;
    final session = ref.read(authControllerProvider).session;
    if (session == null) return false;
    setState(() {
      _busy = true;
      _message = null;
    });
    final detail = jobContractProvider(widget.id);
    try {
      final repository = ref.read(ecosystemRepositoryProvider);
      final fresh = await repository.contract(session.accessToken, widget.id);
      final user = await ref.read(currentUserIdProvider.future);
      if (!mounted ||
          !source.mounted ||
          ref.read(authControllerProvider).session?.accessToken !=
              session.accessToken) {
        return false;
      }
      if (!_canAct(fresh, user) ||
          (submissionId != null &&
              fresh.submissions.firstOrNull?.id != submissionId) ||
          (action == EscrowAction.release &&
              (fresh.submissions.isEmpty ||
                  fresh.submissions.first.id != submissionId ||
                  fresh.amountCents != preview?.amountCents ||
                  fresh.currency != preview?.currency ||
                  fresh.paymentMethod != preview?.paymentMethod ||
                  fresh.payeeId != preview?.payeeId))) {
        throw const EcosystemFailure(
          'This job changed. Review its latest status before continuing.',
        );
      }
      await repository.actOnContract(session.accessToken, widget.id, action);
      if (!mounted) return false;
      ref.invalidate(jobContractsProvider);
      setState(() {
        _releaseRequested = action == EscrowAction.release;
        _message = switch (action) {
          EscrowAction.release => 'Payment release submitted.',
          EscrowAction.dispute => 'Dispute submitted.',
          EscrowAction.refund => 'Refund request submitted.',
        };
      });
      return true;
    } on EcosystemFailure catch (error) {
      if (mounted && source.mounted) {
        ScaffoldMessenger.of(source)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
      return false;
    } finally {
      if (mounted) {
        ref.invalidate(detail);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = jobContractProvider(widget.id);
    final asyncJob = ref.watch(provider);
    final user = ref.watch(currentUserIdProvider);
    final submissionId = widget.submissionId;
    if (submissionId != null) {
      final job = asyncJob.value;
      final submission = job?.submissions
          .where((item) => item.id == submissionId)
          .firstOrNull;
      if (job != null && submission != null) {
        return _SubmissionDrawer(
          job: job,
          submission: submission,
          onReview:
              user is AsyncData<String> &&
                  _canAct(job, user.value) &&
                  job.submissions.first.id == submission.id
              ? (source, action) =>
                    _act(source, action, submissionId: submission.id)
              : null,
        );
      }
      return _Drawer(
        title: 'Submission Details',
        reviewHandle: true,
        children: [
          if (asyncJob.isLoading)
            const LinearProgressIndicator()
          else if (asyncJob.hasError)
            _Failure(asyncJob.error!, () => ref.invalidate(provider))
          else
            const Text('This submission is no longer available.'),
        ],
      );
    }

    final job = asyncJob.value;
    final latest = job?.submissions.firstOrNull;
    final viewer = user.value;
    final canAct =
        job != null && user is AsyncData<String> && _canAct(job, user.value);
    final busy = _busy || _footerAction != null;
    return _Drawer(
      title: widget.escrowDetails ? 'Escrow Contract Details' : 'Job Details',
      busy: busy,
      reviewHandle: true,
      footer: canAct
          ? _jobFooter(latest, busy: busy)
          : widget.escrowDetails &&
                job?.status == 'held' &&
                latest != null &&
                viewer != null &&
                viewer == job?.payeeId
          ? Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: null,
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Work Submitted'),
                ),
              ),
            )
          : null,
      children: [
        if (!_releaseRequested || job?.status != 'released')
          if (_message case final message?)
            Semantics(liveRegion: true, child: Text(message)),
        asyncJob.when(
          loading: () => const LinearProgressIndicator(),
          error: (error, _) => _Failure(error, () => ref.invalidate(provider)),
          data: (job) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              if (_releaseRequested && job.status == 'released')
                _ReviewSurface(
                  padding: const EdgeInsets.all(12),
                  child: Semantics(
                    liveRegion: true,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.check_circle, color: dgeGold),
                      title: const Text('Payment Released'),
                      subtitle: Text(
                        job.provider == null
                            ? _amount(context, job)
                            : '${_amount(context, job)} '
                                  'paid to ${job.provider}',
                      ),
                    ),
                  ),
                ),
              _ContractSummary(
                job: job,
                role: viewer == job.payerId && viewer != null
                    ? 'Client'
                    : viewer == job.payeeId && viewer != null
                    ? 'Provider'
                    : null,
                showId: widget.escrowDetails,
                onViewService: busy
                    ? null
                    : () => _openDrawer<void>(
                        context,
                        _OriginalService(job: job),
                      ),
              ),
              if (widget.escrowDetails)
                _EscrowStageFlow(job: job, viewer: viewer)
              else
                _JobTimeline(job: job, canApprove: canAct),
              _ReviewSection(
                title: 'Deliverables',
                child: Column(
                  spacing: 8,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (latest == null) const Text('No work submitted yet.'),
                    for (final submission in job.submissions)
                      _ReviewSurface(
                        color: const Color(0xFFF7F5F0),
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          leading: const Icon(
                            Icons.inventory_2_outlined,
                            color: dgeGold,
                            size: 21,
                          ),
                          title: Text(
                            submission.text ?? 'Work submission',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          subtitle: Text(
                            _timestamp(context, submission.createdAt),
                            style: _reviewMuted(context),
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: busy
                              ? null
                              : () => _openDrawer<void>(
                                  context,
                                  _SubmissionDrawer(
                                    job: job,
                                    submission: submission,
                                    onReview:
                                        canAct && latest?.id == submission.id
                                        ? (source, action) => _act(
                                            source,
                                            action,
                                            submissionId: submission.id,
                                          )
                                        : null,
                                  ),
                                  review: true,
                                ),
                        ),
                      ),
                  ],
                ),
              ),
              _ReviewProvider(
                job: job,
                messaging: _openingProviderChat,
                onMessage:
                    widget.escrowDetails &&
                        viewer != null &&
                        viewer == job.payerId &&
                        job.payeeId != null &&
                        job.payeeId != viewer &&
                        !busy
                    ? () => _messageProvider(job, job.payeeId!)
                    : null,
              ),
              if (user.hasError)
                _Failure(
                  user.error!,
                  () => ref.invalidate(currentUserIdProvider),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _runFooterAction(
    EscrowAction action, {
    String? submissionId,
  }) async {
    if (_footerAction != null || _busy) return;
    setState(() => _footerAction = action);
    try {
      await _act(context, action, submissionId: submissionId);
    } finally {
      if (mounted) setState(() => _footerAction = null);
    }
  }

  Widget _jobFooter(JobSubmission? latest, {required bool busy}) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: Column(
      spacing: 4,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _EscrowPrimaryButton(
          label: 'Approve & Release Payment',
          loading: _footerAction == EscrowAction.release,
          onPressed: busy || latest == null
              ? null
              : () => _runFooterAction(
                  EscrowAction.release,
                  submissionId: latest.id,
                ),
        ),
        Row(
          spacing: 8,
          children: [
            for (final (action, fill, ink) in [
              (
                EscrowAction.refund,
                const Color(0xFFF3F1EC),
                const Color(0xFF18181B),
              ),
              (
                EscrowAction.dispute,
                const Color(0xFFFEF2F2),
                const Color(0xFFDC2626),
              ),
            ])
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    foregroundColor: ink,
                    backgroundColor: fill,
                    disabledBackgroundColor: fill,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: busy ? null : () => _runFooterAction(action),
                  child: ButtonLoadingLabel(
                    label: _actionLabel(action),
                    loading: _footerAction == action,
                    spinnerColor: ink,
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

class _ContractSummary extends StatelessWidget {
  const _ContractSummary({
    required this.job,
    required this.role,
    required this.showId,
    required this.onViewService,
  });

  final JobContract job;
  final String? role;
  final bool showId;
  final VoidCallback? onViewService;

  @override
  Widget build(BuildContext context) {
    final metadata = [
      ?role,
      if (job.paymentMethod case final payment?)
        switch (payment) {
          'platform' => 'Platform payment',
          'cash' => 'Offline cash',
          _ => _status(payment),
        },
    ];
    return _ReviewSurface(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          JobCardHeading(title: job.title, amount: _amount(context, job)),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: job.status == 'held'
                ? const JobCardStatus(
                    label: 'Held in Escrow',
                    icon: Icons.lock_outline,
                  )
                : _EscrowStatus(status: job.status),
          ),
          if (job.description case final description?) Text(description),
          if (showId)
            Column(
              children: [
                _ReviewId(label: 'Contract ID', id: job.id),
                const Divider(height: 1, color: Color(0xFFF1EFEA)),
              ],
            )
          else if (metadata.isNotEmpty || onViewService != null)
            const Divider(height: 1, color: Color(0xFFF1EFEA)),
          if (metadata.isNotEmpty || onViewService != null)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                if (metadata.isNotEmpty)
                  Text(metadata.join(' · '), style: _reviewMuted(context)),
                if (onViewService != null)
                  TextButton(
                    onPressed: onViewService,
                    style: TextButton.styleFrom(
                      foregroundColor: dgeGold,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 4,
                      children: [
                        Flexible(child: Text('View Original Service')),
                        Icon(Icons.arrow_forward_rounded, size: 15),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ReleaseConfirmation extends StatelessWidget {
  const _ReleaseConfirmation({required this.job});

  final JobContract job;

  @override
  Widget build(BuildContext context) {
    final amount = _amount(context, job);
    final cash = job.paymentMethod == 'cash';
    final theme = Theme.of(context);
    const charcoal = Color(0xFF18181B);
    final valueStyle = theme.textTheme.bodyMedium?.copyWith(
      color: charcoal,
      fontWeight: FontWeight.w600,
    );
    final decimal = amount.lastIndexOf('.');
    return _Drawer(
      title: cash ? 'Confirm Completion' : 'Approve & Release',
      children: [
        const SizedBox(height: 4),
        Text(
          cash
              ? 'Review the service and recorded cash amount.'
              : 'Review the payout details before releasing.',
          style: _reviewMuted(context),
        ),
        const SizedBox(height: 12),
        _ReviewSurface(
          color: const Color(0xFFF8F7F4),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Text(
                cash ? 'CASH AMOUNT' : 'AMOUNT TO RELEASE',
                textAlign: TextAlign.center,
                style: _reviewMuted(context),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text.rich(
                  TextSpan(
                    text: amount.substring(0, decimal),
                    children: [
                      TextSpan(
                        text: amount.substring(decimal),
                        style: TextStyle(
                          fontSize: 18,
                          color: charcoal.withValues(alpha: .45),
                        ),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: charcoal,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Divider(height: 1, color: Color(0xFFECE8E1)),
              _SheetDetail(
                label: 'Service',
                value: job.title,
                style: valueStyle,
              ),
              _ReviewMetadata(
                label: 'Recipient',
                value: _SheetProvider(name: job.provider, style: valueStyle),
              ),
              _SheetDetail(
                label: 'Source',
                value: cash ? 'Offline cash' : 'Escrow Wallet',
                style: valueStyle,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _ReviewSurface(
          color: _escrowGoldTint,
          borderColor: _escrowGoldBorder,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(Icons.info_outline, size: 16, color: dgeGold),
              ),
              Expanded(
                child: Text(
                  cash
                      ? 'This marks the job complete. Cash is handled offline.'
                      : 'The provider’s wallet is credited when the release '
                            'completes. No extra funds leave your wallet. '
                            'This action cannot be undone.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: _escrowGoldInk,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _EscrowPrimaryButton(
          label: cash ? 'Confirm Completion' : 'Release $amount',
          loading: false,
          onPressed: () => Navigator.pop(context, true),
        ),
        Center(
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF6B7280),
            ),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
        ),
      ],
    );
  }
}

class _OriginalService extends StatelessWidget {
  const _OriginalService({required this.job});

  final JobContract job;

  @override
  Widget build(BuildContext context) => _Drawer(
    title: 'Original Service',
    children: [
      _ReviewSurface(
        color: const Color(0xFFF8F7F4),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            JobCardHeading(title: job.title, amount: _amount(context, job)),
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: JobCardStatus(
                label: 'Service Listing',
                icon: Icons.description_outlined,
              ),
            ),
            if (job.description case final description?
                when description.trim().isNotEmpty)
              _ReviewSection(title: 'Description', child: Text(description)),
            const Divider(height: 1, color: Color(0xFFECE8E1)),
            _ReviewMetadata(
              label: 'Provider',
              value: _SheetProvider(name: job.provider),
            ),
            if (job.paymentMethod case final method?)
              _SheetDetail(
                label: 'Payment',
                value: switch (method) {
                  'platform' => 'Platform Escrow',
                  'cash' => 'Offline cash',
                  _ => _status(method),
                },
              ),
            _SheetDetail(
              label: 'Escrow created',
              value: MaterialLocalizations.of(context)
                  .formatShortDate(job.createdAt.toLocal()),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFFF3F1EC),
          foregroundColor: const Color(0xFF18181B),
          minimumSize: const Size.fromHeight(44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onPressed: () => Navigator.pop(context),
        child: const Text('Done'),
      ),
    ],
  );
}

class _SheetDetail extends StatelessWidget {
  const _SheetDetail({required this.label, required this.value, this.style});

  final String label;
  final String value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => _ReviewMetadata(
    label: label,
    value: Text(value, textAlign: TextAlign.end, style: style),
  );
}

class _SheetProvider extends StatelessWidget {
  const _SheetProvider({required this.name, this.style});

  final String? name;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final provider = name?.trim();
    if (provider == null || provider.isEmpty) {
      return Text('Unavailable', style: style);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        CircleAvatar(
          radius: 12,
          backgroundColor: dgeGold.withValues(alpha: .15),
          foregroundColor: _escrowGoldInk,
          child: Text(provider.characters.first.toUpperCase()),
        ),
        Flexible(
          child: Text(provider, textAlign: TextAlign.end, style: style),
        ),
      ],
    );
  }
}

class _ReviewSection extends StatelessWidget {
  const _ReviewSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      Semantics(
        header: true,
        child: Text(title.toUpperCase(), style: _reviewMuted(context)),
      ),
      child,
    ],
  );
}

enum _MilestoneState { complete, current, upcoming }

typedef _Milestone = ({String title, DateTime? date, _MilestoneState state});

class _EscrowStageFlow extends StatelessWidget {
  const _EscrowStageFlow({required this.job, required this.viewer});

  final JobContract job;
  final String? viewer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final submitted = job.submissions.isNotEmpty;
    final locked = job.status == 'held';
    final released = job.status == 'released';
    const gray = Color(0xFFE5E7EB);
    const complete = _MilestoneState.complete;
    const current = _MilestoneState.current;
    const upcoming = _MilestoneState.upcoming;
    final funded =
        locked ||
        released ||
        job.status == 'refunded' ||
        job.status == 'disputed';
    final steps = [
      ('Created', complete),
      ('Funds Held', funded ? complete : upcoming),
      (
        'Submitted',
        !submitted
            ? upcoming
            : locked
            ? current
            : complete,
      ),
      ('Completed', released ? complete : upcoming),
    ];

    Widget node(_MilestoneState state, int number) => switch (state) {
      complete => const CircleAvatar(
        radius: 13,
        backgroundColor: dgeGold,
        foregroundColor: Colors.white,
        child: Icon(Icons.check_rounded, size: 16),
      ),
      current => CircleAvatar(
        radius: 13,
        backgroundColor: _escrowGoldTint,
        child: const CircleAvatar(radius: 6, backgroundColor: dgeGold),
      ),
      upcoming => CircleAvatar(
        radius: 13,
        backgroundColor: gray,
        child: Text(
          '$number',
          style: theme.textTheme.labelSmall?.copyWith(
            color: const Color(0xFF6B7280),
          ),
        ),
      ),
    };

    Widget connector(int left) {
      if (left < 0 || left + 1 >= steps.length) {
        return const Expanded(child: SizedBox.shrink());
      }
      final linked =
          steps[left].$2 == complete && steps[left + 1].$2 != upcoming;
      return Expanded(
        child: Divider(height: 1, thickness: 2, color: linked ? dgeGold : gray),
      );
    }

    return _ReviewSection(
      title: 'Escrow Stage Flow',
      child: _ReviewSurface(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (index, (label, state)) in steps.indexed)
                  Expanded(
                    child: Semantics(
                      label: switch (state) {
                        complete => '$label, complete',
                        current => '$label, current stage',
                        upcoming => '$label, upcoming',
                      },
                      excludeSemantics: true,
                      child: Column(
                        spacing: 6,
                        children: [
                          Row(
                            children: [
                              connector(index - 1),
                              node(state, index + 1),
                              connector(index),
                            ],
                          ),
                          Text(
                            label,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (locked && submitted)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: _escrowGoldTint,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(9),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      const Icon(
                        Icons.schedule_outlined,
                        color: dgeGold,
                        size: 18,
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              'Awaiting Review',
                              style: theme.textTheme.titleSmall,
                            ),
                            Text(
                              viewer != null && viewer == job.payerId
                                  ? 'Review the work before releasing payment.'
                                  : 'The client is reviewing your submission.',
                              style: _reviewMuted(context),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _JobTimeline extends StatelessWidget {
  const _JobTimeline({required this.job, required this.canApprove});

  final JobContract job;
  final bool canApprove;

  @override
  Widget build(BuildContext context) {
    final latest = job.submissions.firstOrNull;
    final steps = <_Milestone>[
      (
        title: 'Escrow created',
        date: job.createdAt,
        state: _MilestoneState.complete,
      ),
      if (latest != null)
        (
          title: 'Work submitted',
          date: latest.createdAt,
          state: _MilestoneState.complete,
        ),
      if (job.status == 'held') ...[
        (
          title: latest == null
              ? 'Held · Awaiting work submission'
              : canApprove
              ? 'Held · Awaiting your approval'
              : 'Held · Awaiting approval',
          date: null,
          state: _MilestoneState.current,
        ),
        (
          title: 'Payment Released',
          date: null,
          state: _MilestoneState.upcoming,
        ),
      ] else
        (
          title: switch (job.status) {
            'released' => 'Payment Released',
            'refunded' => 'Payment refunded',
            'disputed' => 'Dispute under review',
            _ => _status(job.status),
          },
          date: null,
          state: job.status == 'released' || job.status == 'refunded'
              ? _MilestoneState.complete
              : _MilestoneState.current,
        ),
    ];
    return _ReviewSection(
      title: 'Job Timeline',
      child: _ReviewSurface(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, step) in steps.indexed)
              _TimelineRow(step: step, last: index == steps.length - 1),
          ],
        ),
      ),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.step, required this.last});

  final _Milestone step;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final state = step.state;
    final (fill, outline, icon, ink) = switch (state) {
      _MilestoneState.complete => (
        dgeGold,
        dgeGold,
        Icons.check_rounded,
        Colors.white,
      ),
      _MilestoneState.current => (
        _escrowGoldTint,
        _escrowGoldBorder,
        Icons.schedule_rounded,
        _escrowGoldInk,
      ),
      _MilestoneState.upcoming => (
        Colors.white,
        const Color(0xFFD1D5DB),
        null,
        Colors.transparent,
      ),
    };
    final theme = Theme.of(context);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (!last)
          PositionedDirectional(
            start: 11,
            top: 12,
            bottom: -12,
            width: 2,
            child: CustomPaint(
              painter: _TimelineLine(dashed: state != _MilestoneState.complete),
            ),
          ),
        PositionedDirectional(
          start: 0,
          top: 0,
          child: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: fill,
              shape: BoxShape.circle,
              border: Border.all(color: outline),
            ),
            child: icon == null ? null : Icon(icon, size: 14, color: ink),
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(34, 3, 0, last ? 3 : 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 3,
            children: [
              Text(
                step.title,
                semanticsLabel: state == _MilestoneState.upcoming
                    ? '${step.title}, upcoming'
                    : null,
                style: state == _MilestoneState.upcoming
                    ? _reviewMuted(context)
                    : theme.textTheme.labelLarge,
              ),
              if (step.date case final date?)
                Text(_timestamp(context, date), style: _reviewMuted(context)),
            ],
          ),
        ),
      ],
    );
  }
}

class _TimelineLine extends CustomPainter {
  const _TimelineLine({required this.dashed});

  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = dashed ? const Color(0xFFD1D5DB) : dgeGold
      ..strokeWidth = size.width;
    final x = size.width / 2;
    if (!dashed) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      return;
    }
    for (var y = 0.0; y < size.height; y += 7) {
      canvas.drawLine(
        Offset(x, y),
        Offset(x, (y + 4).clamp(0.0, size.height)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_TimelineLine oldDelegate) => oldDelegate.dashed != dashed;
}

class _EscrowPrimaryButton extends StatelessWidget {
  const _EscrowPrimaryButton({
    required this.label,
    required this.loading,
    required this.onPressed,
  });

  final String label;
  final bool loading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    style: FilledButton.styleFrom(
      backgroundColor: dgeGold,
      disabledBackgroundColor: loading ? dgeGold : null,
      foregroundColor: Colors.white,
      minimumSize: const Size.fromHeight(48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    onPressed: onPressed,
    child: ButtonLoadingLabel(
      label: label,
      loading: loading,
      icon: Icons.check_rounded,
    ),
  );
}

class _SubmissionDrawer extends StatefulWidget {
  const _SubmissionDrawer({
    required this.job,
    required this.submission,
    this.onReview,
  });

  final JobContract job;
  final JobSubmission submission;
  final Future<bool> Function(BuildContext, EscrowAction)? onReview;

  @override
  State<_SubmissionDrawer> createState() => _SubmissionDrawerState();
}

class _SubmissionDrawerState extends State<_SubmissionDrawer> {
  EscrowAction? _pendingAction;

  Future<void> _review(EscrowAction action) async {
    final review = widget.onReview;
    if (_pendingAction != null || review == null) return;
    setState(() => _pendingAction = action);
    try {
      if (await review(context, action) &&
          mounted &&
          ModalRoute.isCurrentOf(context) == true) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _pendingAction = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final submission = widget.submission;
    final files = {...submission.images, ...submission.attachments};
    final id = submission.id;
    final canReview = widget.onReview != null;
    final busy = _pendingAction != null;

    return _Drawer(
      title: 'Submission Details',
      busy: busy,
      reviewHandle: true,
      footer: canReview ? _footer(context, busy: busy) : null,
      children: [
        _ReviewSurface(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              JobCardHeading(title: job.title, amount: _amount(context, job)),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: job.status == 'held'
                    ? const JobCardStatus(
                        label: 'Held in Escrow',
                        icon: Icons.lock_outline,
                      )
                    : _EscrowStatus(status: job.status),
              ),
              if (files.isEmpty)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: DecoratedBox(
                    decoration: const ShapeDecoration(
                      color: Color(0xFFF1EFEA),
                      shape: StadiumBorder(),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Text(
                        'No attachments included',
                        style: _reviewMuted(context),
                      ),
                    ),
                  ),
                )
              else
                for (final file in files)
                  _SubmissionAttachment(
                    file: file,
                    image: submission.images.contains(file),
                    enabled: !busy,
                  ),
              if (submission.text case final message?
                  when message.trim().isNotEmpty)
                JobCardNote(text: message, maxLines: null),
              const Divider(height: 1, color: Color(0xFFF1EFEA)),
              _ReviewMetadata(
                label: 'Submitted',
                value: Text(
                  _timestamp(context, submission.createdAt),
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              _ReviewId(label: 'Submission ID', id: id),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _ReviewProvider(job: job),
        if (canReview) ...[
          const SizedBox(height: 14),
          _ReviewSurface(
            color: _escrowGoldTint,
            borderColor: _escrowGoldBorder,
            padding: const EdgeInsets.all(12),
            child: const _ApprovalNotice(),
          ),
        ],
      ],
    );
  }

  Widget _footer(BuildContext context, {required bool busy}) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _EscrowPrimaryButton(
          label: 'Approve & Release Funds',
          loading: _pendingAction == EscrowAction.release,
          onPressed: busy ? null : () => _review(EscrowAction.release),
        ),
        TextButton(
          onPressed: busy ? null : () => _review(EscrowAction.dispute),
          child: ButtonLoadingLabel(
            label: 'Report an Issue',
            filled: false,
            loading: _pendingAction == EscrowAction.dispute,
          ),
        ),
      ],
    ),
  );
}

class _SubmissionAttachment extends StatelessWidget {
  const _SubmissionAttachment({
    required this.file,
    required this.image,
    required this.enabled,
  });

  final Uri file;
  final bool image;
  final bool enabled;

  Future<void> _open(BuildContext context) async {
    if (image) {
      await _openDrawer<void>(
        context,
        _Drawer(
          title: 'Deliverable Preview',
          children: [
            InteractiveViewer(
              child: Image.network(
                file.toString(),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Text('Preview unavailable'),
              ),
            ),
          ],
        ),
      );
      return;
    }
    try {
      if (file.scheme == 'https' &&
          file.host.isNotEmpty &&
          file.userInfo.isEmpty &&
          await launchUrl(file, mode: LaunchMode.externalApplication)) {
        return;
      }
    } on Exception {
      // The same recovery applies if no app can open this link.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the attachment.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filename = file.pathSegments
        .where((part) => part.isNotEmpty)
        .lastOrNull;
    return _ReviewSurface(
      color: const Color(0xFFFAFAF9),
      padding: EdgeInsets.zero,
      child: Row(
        children: [
          Expanded(
            child: ListTile(
              contentPadding: const EdgeInsetsDirectional.only(start: 10),
              onTap: enabled ? () => _open(context) : null,
              leading: Icon(
                image ? Icons.image_outlined : Icons.attach_file,
                color: dgeGold,
              ),
              title: Text(
                filename ?? file.host,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge,
              ),
              subtitle: Text(
                image ? 'Preview image' : file.host,
                style: _reviewMuted(context),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Icon(
                image ? Icons.chevron_right : Icons.open_in_new,
                size: 18,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Copy attachment link',
            icon: const Icon(Icons.copy_outlined, size: 17),
            onPressed: enabled
                ? () => _copyReviewValue(
                    context,
                    file.toString(),
                    'Attachment link copied.',
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

class _ReviewProvider extends StatelessWidget {
  const _ReviewProvider({
    required this.job,
    this.onMessage,
    this.messaging = false,
  });

  final JobContract job;
  final VoidCallback? onMessage;
  final bool messaging;

  @override
  Widget build(BuildContext context) {
    final name = job.provider?.trim();
    final nameAvailable = name != null && name.isNotEmpty;
    final theme = Theme.of(context);
    return _ReviewSection(
      title: 'Service Provider',
      child: _ReviewSurface(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          spacing: 10,
          children: [
            CircleAvatar(
              radius: 17,
              backgroundColor: dgeGold.withValues(alpha: .16),
              foregroundColor: _escrowGoldInk,
              child: nameAvailable
                  ? Text(name.characters.first.toUpperCase())
                  : const Icon(Icons.person_outline, size: 18),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    nameAvailable ? name : 'Provider details unavailable',
                    style: theme.textTheme.labelLarge,
                  ),
                  if (job.providerEmail case final email?)
                    SelectableText(email, style: _reviewMuted(context)),
                ],
              ),
            ),
            if (onMessage != null || messaging)
              IconButton.filled(
                tooltip: 'Message provider',
                onPressed: messaging ? null : onMessage,
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFFF8F7F4),
                  disabledBackgroundColor: const Color(0xFFF8F7F4),
                  foregroundColor: _escrowGoldInk,
                  minimumSize: const Size.square(36),
                  padding: EdgeInsets.zero,
                ),
                icon: messaging
                    ? TickerMode(
                        enabled: ModalRoute.isCurrentOf(context) != false,
                        child: const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : const Icon(Icons.chat_bubble_outline, size: 17),
              ),
          ],
        ),
      ),
    );
  }
}

class _ApprovalNotice extends StatelessWidget {
  const _ApprovalNotice();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        const Icon(Icons.info_outline, size: 19, color: dgeGold),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(
                'Waiting for Approval',
                style: textTheme.titleSmall?.copyWith(
                  color: _escrowGoldInk,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                'Review the submitted work before releasing payment.',
                style: textTheme.bodySmall?.copyWith(color: _escrowGoldInk),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReviewSurface extends StatelessWidget {
  const _ReviewSurface({
    required this.child,
    required this.padding,
    this.color = Colors.white,
    this.borderColor = const Color(0xFFECE8E1),
  });

  final Widget child;
  final EdgeInsets padding;
  final Color color;
  final Color borderColor;

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: borderColor),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

class _ReviewMetadata extends StatelessWidget {
  const _ReviewMetadata({required this.label, required this.value});

  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      Expanded(child: Text(label, style: _reviewMuted(context))),
      Expanded(
        flex: 2,
        child: Align(alignment: AlignmentDirectional.centerEnd, child: value),
      ),
    ],
  );
}

class _ReviewId extends StatelessWidget {
  const _ReviewId({required this.label, required this.id});

  final String label;
  final String id;

  @override
  Widget build(BuildContext context) {
    final displayId = id.length > 18
        ? '${id.substring(0, 8)}…${id.substring(id.length - 6)}'
        : id;
    return _ReviewMetadata(
      label: label,
      value: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        spacing: 4,
        children: [
          Flexible(
            child: Text(
              displayId,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(fontFamily: 'monospace'),
            ),
          ),
          IconButton(
            tooltip: 'Copy ${label[0].toLowerCase() + label.substring(1)}',
            icon: const Icon(Icons.copy_outlined, size: 17),
            onPressed: () => _copyReviewValue(context, id, '$label copied.'),
          ),
        ],
      ),
    );
  }
}

TextStyle? _reviewMuted(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: const Color(0xFF6B7280));

Future<void> _copyReviewValue(
  BuildContext context,
  String value,
  String confirmation,
) async {
  var message = confirmation;
  try {
    await Clipboard.setData(ClipboardData(text: value));
  } on PlatformException {
    message = 'Could not copy. Please try again.';
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class _EscrowStatus extends StatelessWidget {
  const _EscrowStatus({required this.status, this.compact = false});

  final String status;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (icon, background, foreground) = switch (status) {
      'held' => (Icons.lock_outline, dgeGold, Colors.white),
      'released' => (
        Icons.check_circle_outline,
        colors.secondaryContainer,
        colors.onSecondaryContainer,
      ),
      'disputed' => (
        Icons.gavel_outlined,
        colors.errorContainer,
        colors.onErrorContainer,
      ),
      'refunded' => (
        Icons.undo,
        colors.tertiaryContainer,
        colors.onTertiaryContainer,
      ),
      _ => (
        Icons.shield_outlined,
        colors.surfaceContainerHighest,
        colors.onSurface,
      ),
    };
    if (compact) {
      return DecoratedBox(
        decoration: ShapeDecoration(
          color: status == 'held' ? dgeGold.withValues(alpha: .16) : background,
          shape: const StadiumBorder(),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text(
            status == 'held' ? 'Held in Escrow' : _status(status),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: status != 'held'
                  ? foreground
                  : Theme.of(context).brightness == Brightness.dark
                  ? _escrowGoldOnDark
                  : _escrowGoldInk,
            ),
          ),
        ),
      );
    }
    return Chip(
      backgroundColor: background,
      avatar: Icon(icon, color: foreground, size: 16),
      label: Text(_status(status), style: TextStyle(color: foreground)),
      side: BorderSide.none,
    );
  }
}

class _Drawer extends StatelessWidget {
  const _Drawer({
    required this.title,
    required this.children,
    this.busy = false,
    this.reviewHandle = false,
    this.footer,
  });

  final String title;
  final List<Widget> children;
  final bool busy;
  final bool reviewHandle;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (reviewHandle)
            DgeDrawerHandle(label: '$title drawer handle', enabled: !busy),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: busy ? null : () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          if (busy && footer == null) const LinearProgressIndicator(),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(16, 0, 16, footer == null ? 20 : 8),
              children: children,
            ),
          ),
          ?footer,
        ],
      ),
    ),
  );
}

class _Failure extends StatelessWidget {
  const _Failure(this.error, this.retry);

  final Object error;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(
        error is EcosystemFailure
            ? (error as EcosystemFailure).message
            : 'Could not load this job.',
      ),
      TextButton(onPressed: retry, child: const Text('Retry')),
    ],
  );
}

bool _canAct(JobContract job, String user) =>
    job.status == 'held' && job.payerId == user;

String _actionLabel(EscrowAction action) => switch (action) {
  EscrowAction.release => 'Approve & Release',
  EscrowAction.dispute => 'Dispute Contract',
  EscrowAction.refund => 'Request Refund',
};

String _status(String status) => status.isEmpty
    ? 'Unknown'
    : '${status[0].toUpperCase()}${status.substring(1).replaceAll('_', ' ')}';

String _amount(BuildContext context, JobContract job) =>
    _money(context, job.amountCents, job.currency);

String _money(BuildContext context, int cents, String? currency) {
  final whole = MaterialLocalizations.of(context).formatDecimal(cents ~/ 100);
  final fraction = (cents % 100).toString().padLeft(2, '0');
  return [currency, '$whole.$fraction'].nonNulls.join(' ');
}

String _timestamp(BuildContext context, DateTime date) {
  final local = date.toLocal();
  final format = MaterialLocalizations.of(context);
  return '${format.formatMediumDate(local)} · '
      '${format.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}
