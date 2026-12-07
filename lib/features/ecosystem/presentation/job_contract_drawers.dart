import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/dge_bottom_sheet.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../../core/widgets/dge_drawer_handle.dart';
import '../../../core/widgets/button_loading_label.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/ecosystem_repository.dart';
import 'ecosystem_providers.dart';
import 'job_card.dart';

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
  static const _filters = ['all', 'held', 'released', 'refunded', 'disputed'];
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ref
        .watch(jobContractsProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) =>
              _Failure(error, () => ref.invalidate(jobContractsProvider)),
          data: (items) {
            final held = items.where((job) => job.status == 'held');
            final totals = <String, int>{};
            for (final job in held) {
              final currency = job.currency ?? 'NGN';
              totals.update(
                currency,
                (value) => value + job.amountCents,
                ifAbsent: () => job.amountCents,
              );
            }
            final visible = items.where(
              (job) => _filter == 'all' || job.status.toLowerCase() == _filter,
            );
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
                  Card(
                    color: theme.brightness == Brightness.dark
                        ? const Color(0xFF242424)
                        : Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.verified_user_outlined),
                            title: const Text('Smart Escrow'),
                            subtitle: Text('${held.length} held contracts'),
                          ),
                          for (final entry in totals.entries)
                            Text(
                              _money(context, entry.value, entry.key),
                              style: theme.textTheme.headlineSmall,
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final filter in _filters)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(_status(filter)),
                              selected: _filter == filter,
                              onSelected: (_) =>
                                  setState(() => _filter = filter),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (visible.isEmpty)
                    _Panel(
                      title: _filter == 'all'
                          ? 'No escrow contracts yet'
                          : 'No $_filter contracts',
                      children: [
                        Icon(
                          _filter == 'disputed'
                              ? Icons.gavel_outlined
                              : Icons.shield_outlined,
                          color: theme.colorScheme.primary,
                        ),
                        Text(
                          _filter == 'disputed'
                              ? 'Disputed contracts will appear here.'
                              : 'Contracts with this status will appear here.',
                        ),
                      ],
                    ),
                  for (final job in visible)
                    _JobContractCard(job: job, escrowDetails: true),
                ],
              ),
            );
          },
        );
  }
}

class _JobContractCard extends StatelessWidget {
  const _JobContractCard({
    required this.job,
    this.submission,
    this.escrowDetails = false,
  });

  final JobContract job;
  final JobSubmission? submission;
  final bool escrowDetails;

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
              _ContractDrawer(
                id: job.id,
                submissionId: submission?.id,
                escrowDetails: escrowDetails,
              ),
              review: true,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Flexible(
                  child: Text(
                    escrowDetails
                        ? 'View Contract'
                        : submission == null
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
      Builder(
        builder: (context) => _Drawer(
          title: _actionLabel(action),
          children: [
            Text(switch (action) {
              EscrowAction.release =>
                'Release the held escrow amount to the provider?',
              EscrowAction.dispute => 'Open a dispute for this escrow?',
              EscrowAction.refund => 'Send a refund request for this escrow?',
            }),
            if (action == EscrowAction.release && preview != null)
              _Panel(
                title: preview.title,
                children: [
                  Text(_amount(context, preview)),
                  if (preview.provider case final name?)
                    Text('Provider · $name'),
                ],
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
      footer: canAct ? _jobFooter(latest, busy: busy) : null,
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
                onViewService: busy || job.description == null
                    ? null
                    : () => _openDrawer<void>(
                        context,
                        _Drawer(
                          title: 'Original Service',
                          children: [
                            _Panel(
                              title: job.title,
                              children: [Text(job.description!)],
                            ),
                          ],
                        ),
                      ),
              ),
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
              _ReviewProvider(job: job),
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
            for (final action in [EscrowAction.refund, EscrowAction.dispute])
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: action == EscrowAction.dispute
                        ? const Color(0xFFB91C1C)
                        : const Color(0xFF4B5563),
                    side: const BorderSide(color: Color(0xFFE1DFDA)),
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
                    filled: false,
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
          if (showId) SelectableText('Contract ID · ${job.id}'),
          if (metadata.isNotEmpty || onViewService != null) ...[
            const Divider(height: 1, color: Color(0xFFF1EFEA)),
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
                      foregroundColor: const Color(0xFF76570D),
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
        ],
      ),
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
        const Color(0xFFFDF6E3),
        const Color(0xFFF3E2B3),
        Icons.schedule_rounded,
        const Color(0xFF76570D),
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
    final displayId = id.length > 18
        ? '${id.substring(0, 8)}…${id.substring(id.length - 6)}'
        : id;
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
              _ReviewMetadata(
                label: 'Submission ID',
                value: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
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
                      tooltip: 'Copy submission ID',
                      icon: const Icon(Icons.copy_outlined, size: 17),
                      onPressed: () => _copyReviewValue(
                        context,
                        id,
                        'Submission ID copied.',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _ReviewProvider(job: job),
        if (canReview) ...[
          const SizedBox(height: 14),
          const _ReviewSurface(
            color: Color(0xFFFDF6E3),
            borderColor: Color(0xFFF3E2B3),
            padding: EdgeInsets.all(12),
            child: _ApprovalNotice(),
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
  const _ReviewProvider({required this.job});

  final JobContract job;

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
              foregroundColor: const Color(0xFF76570D),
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
    const ink = Color(0xFF76570D);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        const Icon(Icons.info_outline, size: 19, color: ink),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(
                'Waiting for Approval',
                style: textTheme.titleSmall?.copyWith(
                  color: ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                'Review the submitted work before releasing payment.',
                style: textTheme.bodySmall?.copyWith(color: ink),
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
  const _EscrowStatus({required this.status});

  final String status;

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

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          ...children,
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
