import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_app_bar.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/ecosystem_repository.dart';
import 'ecosystem_providers.dart';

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
                    _Panel(
                      title: row.job.title,
                      children: [
                        Text(
                          '${_status(row.job.status)} · '
                          '${_amount(context, row.job)}',
                        ),
                        if (row.job.provider case final provider?)
                          Text('Provider · $provider'),
                        if (row.submission case final submission?) ...[
                          Text(_timestamp(context, submission.createdAt)),
                          if (submission.text case final message?)
                            Text(
                              message,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ] else if (row.job.description case final description?)
                          Text(
                            description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        const SizedBox(height: 8),
                        FilledButton(
                          onPressed: () => _openDrawer<void>(
                            context,
                            _ContractDrawer(
                              id: row.job.id,
                              submissionId: row.submission?.id,
                            ),
                          ),
                          child: Text(
                            row.submission == null
                                ? 'Workstream & Details'
                                : 'View Submission',
                          ),
                        ),
                      ],
                    ),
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
                    color: theme.colorScheme.primaryContainer,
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
                    _Panel(
                      title: job.title,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 12,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _EscrowStatus(status: job.status),
                            Text(
                              _amount(context, job),
                              style: theme.textTheme.titleMedium,
                            ),
                          ],
                        ),
                        if (job.provider case final provider?)
                          Text('Provider · $provider'),
                        Text(_timestamp(context, job.createdAt)),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () => _openDrawer<void>(
                            context,
                            _ContractDrawer(id: job.id, escrowDetails: true),
                          ),
                          icon: const Icon(Icons.receipt_long_outlined),
                          label: const Text('View Contract'),
                        ),
                      ],
                    ),
                ],
              ),
            );
          },
        );
  }
}

Future<T?> _openDrawer<T>(BuildContext context, Widget child) =>
    showModalBottomSheet<T>(
      context: context,
      builder: (_) => child,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
    );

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
          approve:
              user is AsyncData<String> &&
                  _canAct(job, user.value) &&
                  job.submissions.first.id == submission.id
              ? (source) => _act(
                  source,
                  EscrowAction.release,
                  submissionId: submission.id,
                )
              : null,
        );
      }
      return _Drawer(
        title: 'Submission Details',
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

    return _Drawer(
      title: widget.escrowDetails ? 'Escrow Contract Details' : 'Job Details',
      busy: _busy,
      children: [
        if (!_releaseRequested || asyncJob.value?.status != 'released')
          if (_message case final message?)
            Semantics(liveRegion: true, child: Text(message)),
        asyncJob.when(
          loading: () => const LinearProgressIndicator(),
          error: (error, _) => _Failure(error, () => ref.invalidate(provider)),
          data: (job) {
            final canAct =
                user is AsyncData<String> && _canAct(job, user.value);
            final latest = job.submissions.firstOrNull;
            final viewer = user.value;
            final role = viewer == null
                ? null
                : viewer == job.payerId
                ? 'Client'
                : viewer == job.payeeId
                ? 'Provider'
                : null;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_releaseRequested && job.status == 'released')
                  _Panel(
                    title: 'Payment Released',
                    children: [
                      const Icon(
                        Icons.check_circle_outline,
                        color: dgeGold,
                        size: 40,
                      ),
                      Text(_amount(context, job), textAlign: TextAlign.center),
                      if (job.provider case final name?)
                        Text('Paid to $name', textAlign: TextAlign.center),
                    ],
                  ),
                _Panel(
                  title: job.title,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        if (role != null) Chip(label: Text(role)),
                        if (widget.escrowDetails)
                          _EscrowStatus(status: job.status)
                        else
                          Chip(label: Text('Escrow ${_status(job.status)}')),
                      ],
                    ),
                    Text(
                      _amount(context, job),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    if (job.description case final description?)
                      Text(description),
                    if (widget.escrowDetails)
                      SelectableText('Contract ID · ${job.id}'),
                    if (job.paymentMethod case final method?)
                      Text('Payment · ${_status(method)}'),
                  ],
                ),
                _Panel(
                  title: 'Job Timeline',
                  children: [
                    _event(context, 'Escrow created', date: job.createdAt),
                    if (latest != null)
                      _event(context, 'Work submitted', date: latest.createdAt),
                    _event(context, 'Current status · ${_status(job.status)}'),
                  ],
                ),
                _Panel(
                  title: 'Submitted Work / Deliverables',
                  children: [
                    if (job.submissions.isEmpty)
                      const Text('No work submitted yet.'),
                    for (final submission in job.submissions)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          submission.text ?? 'Work submission',
                          maxLines: 2,
                        ),
                        subtitle: Text(
                          _timestamp(context, submission.createdAt),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _busy
                            ? null
                            : () => _openDrawer<void>(
                                context,
                                _SubmissionDrawer(
                                  job: job,
                                  submission: submission,
                                  approve: canAct && latest?.id == submission.id
                                      ? (source) => _act(
                                          source,
                                          EscrowAction.release,
                                          submissionId: submission.id,
                                        )
                                      : null,
                                ),
                              ),
                      ),
                  ],
                ),
                _ProviderPanel(job: job),
                if (user.hasError)
                  _Failure(
                    user.error!,
                    () => ref.invalidate(currentUserIdProvider),
                  ),
                if (canAct) ...[
                  FilledButton(
                    onPressed: _busy || latest == null
                        ? null
                        : () => _act(
                            context,
                            EscrowAction.release,
                            submissionId: latest.id,
                          ),
                    child: const Text('Approve & Release Payment'),
                  ),
                  for (final action in [
                    EscrowAction.dispute,
                    EscrowAction.refund,
                  ])
                    OutlinedButton(
                      onPressed: _busy ? null : () => _act(context, action),
                      child: Text(_actionLabel(action)),
                    ),
                ],
                if (job.description != null)
                  TextButton(
                    onPressed: () => _openDrawer<void>(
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
                    child: const Text('View Original Service'),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _SubmissionDrawer extends StatefulWidget {
  const _SubmissionDrawer({
    required this.job,
    required this.submission,
    this.approve,
  });

  final JobContract job;
  final JobSubmission submission;
  final Future<bool> Function(BuildContext)? approve;

  @override
  State<_SubmissionDrawer> createState() => _SubmissionDrawerState();
}

class _SubmissionDrawerState extends State<_SubmissionDrawer> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final submission = widget.submission;
    return _Drawer(
      title: 'Submission Details',
      busy: _busy,
      children: [
        _Panel(
          title: job.title,
          children: [
            Text('Escrow · ${_amount(context, job)}'),
            if (submission.images.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Center(
                  child: Icon(
                    Icons.inventory_2_outlined,
                    size: 44,
                    color: dgeGold,
                  ),
                ),
              ),
            for (final image in submission.images) ...[
              Image.network(
                image.toString(),
                height: 160,
                fit: BoxFit.cover,
                cacheWidth: 720,
                errorBuilder: (_, _, _) => const Text('Preview unavailable'),
              ),
              TextButton(
                onPressed: () => _openDrawer<void>(
                  context,
                  _Drawer(
                    title: 'Deliverable Preview',
                    children: [
                      InteractiveViewer(
                        child: Image.network(
                          image.toString(),
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) =>
                              const Text('Preview unavailable'),
                        ),
                      ),
                    ],
                  ),
                ),
                child: const Text('View Full Image'),
              ),
            ],
            if (submission.text case final message?) Text(message),
            Text('Submitted ${_timestamp(context, submission.createdAt)}'),
            SelectableText('Submission ID · ${submission.id}'),
            for (final attachment in {
              ...submission.attachments,
              ...submission.images,
            })
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.attach_file),
                title: Text(
                  attachment.pathSegments.lastOrNull ?? attachment.host,
                ),
                subtitle: Text(attachment.host),
                trailing: IconButton(
                  tooltip: 'Copy attachment link',
                  icon: const Icon(Icons.copy),
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: attachment.toString()),
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Attachment link copied.'),
                        ),
                      );
                    }
                  },
                ),
              ),
          ],
        ),
        _ProviderPanel(job: job),
        if (widget.approve case final approve?) ...[
          const _Panel(
            title: 'Waiting for Approval',
            children: [
              Text('Review the submitted work before releasing payment.'),
            ],
          ),
          FilledButton(
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    try {
                      if (await approve(context) && context.mounted) {
                        Navigator.of(context).pop();
                      }
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
            child: const Text('Approve & Release'),
          ),
        ],
      ],
    );
  }
}

class _EscrowStatus extends StatelessWidget {
  const _EscrowStatus({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (icon, background, foreground) = switch (status) {
      'held' => (
        Icons.lock_outline,
        colors.primaryContainer,
        colors.onPrimaryContainer,
      ),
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
  });

  final String title;
  final List<Widget> children;
  final bool busy;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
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
          if (busy) const LinearProgressIndicator(),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              children: children,
            ),
          ),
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

class _ProviderPanel extends StatelessWidget {
  const _ProviderPanel({required this.job});

  final JobContract job;

  @override
  Widget build(BuildContext context) => _Panel(
    title: 'Service Provider',
    children: [
      Text(job.provider ?? 'Provider details unavailable'),
      if (job.providerEmail case final email?) SelectableText(email),
    ],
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

Widget _event(BuildContext context, String title, {DateTime? date}) => ListTile(
  contentPadding: EdgeInsets.zero,
  leading: const Icon(Icons.check_circle_outline, color: dgeGold),
  title: Text(title),
  subtitle: date == null ? null : Text(_timestamp(context, date)),
);
