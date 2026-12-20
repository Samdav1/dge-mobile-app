import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../../core/widgets/dge_bottom_sheet.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../ecosystem/domain/ecosystem_repository.dart';
import '../../ecosystem/presentation/job_card.dart';
import '../../ecosystem/presentation/job_contract_drawers.dart';
import '../data/ride_socket.dart';
import '../data/workspace_api.dart';
import '../data/workspace_socket.dart';
import 'workspace_ui.dart';
import 'inbox_page.dart';

typedef _OfferFeed = ({String? user, List<WorkspaceRow> rows});

final FutureProvider<_OfferFeed> _offers =
    FutureProvider.autoDispose<_OfferFeed>((ref) async {
      final api = ref.watch(workspaceApiProvider);
      final rows = await api.list('price_negotiation/');
      final user = field(await api.read('users/me'), 'id');
      return (user: user, rows: rows);
    }, retry: (_, _) => null);

final StreamProvider<String> _offerUpdates = StreamProvider.autoDispose((ref) {
  final token = ref.watch(
    authControllerProvider.select((state) => state.session?.accessToken),
  );
  if (token == null) return const Stream<String>.empty();
  final uri = rideSocketUri(
    ref.watch(workspaceApiProvider).apiBaseUrl,
    token,
    websocketBase: const String.fromEnvironment('DGE_WS_BASE_URL'),
  );
  if (uri == null) return const Stream<String>.empty();
  return watchWorkspaceSocket<String>(
    uri,
    onConnected: '',
    decode: (event) {
      if (event is! String) return null;
      try {
        final data = jsonDecode(event);
        if (data is WorkspaceRow && data['action'] == 'negotiation_updated') {
          return field(data, 'negotiation_id');
        }
      } on FormatException {
        return null;
      }
      return null;
    },
  );
});

enum _OfferFilter { outgoing, incoming }

typedef _LinkedEscrow = ({String id, String? status});

final FutureProvider<Map<String, _LinkedEscrow>> _acceptedEscrows =
    FutureProvider.autoDispose<Map<String, _LinkedEscrow>>((ref) async {
      final rows = await ref
          .watch(workspaceApiProvider)
          .list('escrow/escrows/');
      return {
        for (final row in rows)
          if (field(row, 'payment_negotiation_id') case final offer?)
            if (field(row, 'id') case final escrow?)
              offer: (id: escrow, status: field(row, 'status')),
      };
    }, retry: (_, _) => null);

final FutureProviderFamily<String?, String> _postedJobTitle = FutureProvider
    .autoDispose
    .family<String?, String>((ref, id) async {
      final job = await ref
          .watch(workspaceApiProvider)
          .readOptional('posted_jobs/${Uri.encodeComponent(id)}');
      return field(job, 'title');
    }, retry: (_, _) => null);

class NegotiationsPage extends ConsumerStatefulWidget {
  const NegotiationsPage({
    this.acceptedOnly = false,
    this.navigation,
    this.onBrowseJobs,
    super.key,
  });

  final bool acceptedOnly;
  final Widget? navigation;
  final VoidCallback? onBrowseJobs;

  @override
  ConsumerState<NegotiationsPage> createState() => _NegotiationsPageState();
}

class _NegotiationsPageState extends ConsumerState<NegotiationsPage> {
  _OfferFilter _filter = _OfferFilter.outgoing;
  var _busy = false;

  String _title(WorkspaceRow row) {
    if (field(row, 'posted_job_id') case final id?) {
      return field(objectField(row, 'posted_job'), 'title') ??
          ref.watch(_postedJobTitle(id)).value ??
          field(objectField(row, 'services'), 'name') ??
          'Job bid';
    }
    return field(objectField(row, 'services'), 'name') ?? 'Service offer';
  }

  String? _direction(WorkspaceRow row, String? user) {
    if (user != null && user == field(row, 'receiver_id')) return 'incoming';
    if (user != null && user == field(row, 'initiator_id')) return 'outgoing';
    return field(row, 'negotiation_type');
  }

  String? _counterparty(WorkspaceRow row, String? direction) => field(
    objectField(row, direction == 'incoming' ? 'initiator' : 'receiver'),
    'username',
  );

  void _selectFilter(_OfferFilter filter) {
    if (_filter == filter) return;
    unawaited(HapticFeedback.lightImpact());
    setState(() => _filter = filter);
  }

  Future<void> _chat(String offerId, String recipient, String title) async {
    final api = ref.read(workspaceApiProvider);
    setState(() => _busy = true);
    try {
      final rows = await api.list('conversations/conversations');
      final existing = rows.where((row) {
        final metadata = objectField(row, 'metadataInfo');
        return field(row, 'id') != null &&
            field(metadata, 'type') == 'negotiation_chat' &&
            field(metadata, 'negotiation_id') == offerId;
      }).firstOrNull;
      if (!mounted || !identical(api, ref.read(workspaceApiProvider))) return;
      final conversation =
          existing ??
          await api.write(
            'conversations/create_conversations',
            data: {
              'type': 'private',
              'title': title,
              'recipient_id': recipient,
              'metadataInfo': {
                'type': 'negotiation_chat',
                'negotiation_id': offerId,
              },
            },
          );
      final id = field(conversation, 'id');
      if (!mounted || !identical(api, ref.read(workspaceApiProvider))) return;
      if (id == null) {
        throw const WorkspaceFailure('Could not open the offer conversation.');
      }
      await WorkspaceConversation.open(
        context,
        id: id,
        title: title,
        metadata:
            objectField(conversation, 'metadataInfo') ??
            {'negotiation_id': offerId},
        showPartnerName: true,
        listenForUpdates: true,
      );
    } on WorkspaceFailure catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    WorkspaceRow row,
    String? user, {
    required String title,
    _LinkedEscrow? escrow,
  }) async {
    if (_busy) return;
    final direction = _direction(row, user);
    final id = field(row, 'id');
    final status = field(row, 'status')?.toLowerCase();
    final initiator = field(row, 'initiator_id');
    final receiver = field(row, 'receiver_id');
    final recipient = user == null
        ? null
        : user == initiator
        ? receiver
        : user == receiver
        ? initiator
        : null;
    final canChat = id != null && recipient != null && recipient != user;
    final eligible =
        id != null &&
        user != null &&
        user == field(row, 'receiver_id') &&
        status == 'pending';
    final serviceOwner = field(objectField(row, 'services'), 'user_id');
    final otherRole = recipient == serviceOwner && recipient != null
        ? 'Provider'
        : serviceOwner != null || direction == 'incoming'
        ? 'Client'
        : null;
    final messageLabel = otherRole == null
        ? 'Message About Offer'
        : 'Message $otherRole';
    unawaited(HapticFeedback.lightImpact());
    final update = await showDgeBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      builder: (sheetContext) => WorkspaceDrawer(
        title: widget.acceptedOnly && status == 'accepted'
            ? 'Accepted Offer'
            : 'Negotiation Breakdown',
        children: [
          JobCardSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: Theme.of(sheetContext).textTheme.titleMedium,
                      ),
                    ),
                    Flexible(
                      child: Align(
                        alignment: AlignmentDirectional.topEnd,
                        child: _OfferStatus(status),
                      ),
                    ),
                  ],
                ),
                Text(status == 'accepted' ? 'Agreed price' : 'Proposed price'),
                Text(
                  _negotiationAmount(sheetContext, row['proposed_price_cents']),
                  style: Theme.of(sheetContext).textTheme.headlineSmall,
                ),
                if (_counterparty(row, direction) case final person?)
                  JobCardMetadata(
                    name: person,
                    role: otherRole ?? 'Counterparty',
                    date: null,
                  ),
                if (field(row, 'message') case final note?
                    when note.trim().isNotEmpty)
                  JobCardNote(text: note),
                if (_paymentLabel(row) case final payment?)
                  Row(
                    spacing: 6,
                    children: [
                      Icon(
                        field(row, 'payment_method') == 'platform'
                            ? Icons.lock_outline
                            : Icons.payments_outlined,
                        color: dgeGold,
                        size: 16,
                      ),
                      Flexible(child: Text(payment)),
                    ],
                  ),
              ],
            ),
          ),
          if (status == 'accepted')
            _NegotiationProgress(active: escrow?.status == 'held'),
          const SizedBox(height: 12),
          if (canChat || escrow != null)
            Row(
              spacing: 8,
              children: [
                if (escrow != null)
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(sheetContext, 'escrow'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFF3F1EC),
                        foregroundColor: const Color(0xFF18181B),
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'View Contract',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                if (canChat)
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => Navigator.pop(sheetContext, 'chat'),
                      style: _negotiationActionStyle(),
                      icon: const Icon(Icons.chat_bubble_outline, size: 16),
                      label: Text(messageLabel, textAlign: TextAlign.center),
                    ),
                  ),
              ],
            ),
          if (eligible) ...[
            FilledButton(
              onPressed: () => Navigator.pop(sheetContext, 'accepted'),
              child: const Text('Accept Offer'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(sheetContext, 'countered'),
              child: const Text('Make Counteroffer'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(sheetContext, 'rejected'),
              child: const Text('Decline Offer'),
            ),
          ],
        ],
      ),
    );
    if (!context.mounted || update == null) return;
    if (update == 'escrow' && escrow != null) {
      await openJobContractDetails(context, escrow.id);
      return;
    }
    if (update == 'chat' && canChat) {
      await _chat(id, recipient, title);
      return;
    }
    if (!eligible) return;
    final path = 'price_negotiation/${Uri.encodeComponent(id)}';
    final api = ref.read(workspaceApiProvider);
    if (update == 'countered') {
      final saved = await workspaceDrawer<bool>(
        context,
        WorkspaceForm(
          title: 'Counteroffer',
          fields: const ['Proposed price', 'Message (optional)'],
          currencyFields: const {'Proposed price'},
          messageFields: const {'Message (optional)'},
          validators: {
            'Proposed price': (value) => workspaceCents(value ?? '') == null
                ? 'Enter a valid price.'
                : null,
          },
          button: 'Send Counteroffer',
          submit: (values) async {
            final cents = workspaceCents(values['Proposed price']!);
            if (cents == null) {
              throw const WorkspaceFailure('Enter a valid price.');
            }
            await api.write(
              path,
              method: 'PATCH',
              data: {
                'status': 'countered',
                'proposed_price_cents': cents,
                if (values['Message (optional)']!.isNotEmpty)
                  'message': values['Message (optional)'],
              },
            );
          },
        ),
      );
      if (context.mounted && saved == true) ref.invalidate(_offers);
      return;
    }
    final accepting = update == 'accepted';
    final amount = _negotiationAmount(context, row['proposed_price_cents']);
    final buyerCanChoose =
        accepting &&
        (field(row, 'posted_job_id') != null ||
            (serviceOwner != null &&
                serviceOwner == initiator &&
                serviceOwner != receiver));
    var refreshRequired = false;
    final saved = await workspaceDrawer<bool>(
      context,
      WorkspaceForm(
        title: accepting ? 'Accept Offer · $amount' : 'Decline Offer',
        fields: [if (buyerCanChoose) 'Payment method'],
        choices: const {
          'Payment method': ['Platform wallet', 'Cash'],
        },
        initial: {
          if (buyerCanChoose)
            'Payment method': field(row, 'payment_method') == 'cash'
                ? 'Cash'
                : 'Platform wallet',
        },
        button: accepting ? 'Confirm Acceptance' : 'Confirm Decline',
        errorCardTitle: accepting
            ? 'Could not accept the offer'
            : 'Could not decline the offer',
        refreshErrorAction: 'Refresh offers',
        submit: (values) async {
          try {
            await api.decideNegotiation(
              id,
              accept: accepting,
              paymentMethod: buyerCanChoose
                  ? (values['Payment method'] == 'Cash' ? 'cash' : 'platform')
                  : null,
            );
          } on EcosystemFailure catch (failure) {
            refreshRequired = failure.requiresRefresh;
            rethrow;
          }
        },
      ),
    );
    if (!context.mounted || (saved != true && !refreshRequired)) return;
    ref.invalidate(_offers);
    if (accepting) ref.invalidate(_acceptedEscrows);
    if (saved != true) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(accepting ? 'Offer accepted.' : 'Offer declined.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(_offerUpdates, (_, event) {
      if (event is AsyncData<String>) {
        ref.invalidate(_offers);
        ref.invalidate(_acceptedEscrows);
      }
    });
    if (widget.acceptedOnly) {
      final offers = ref.watch(_offers);
      final hasAccepted = offers.value?.rows.any(_isAccepted) ?? false;
      final escrows = hasAccepted ? ref.watch(_acceptedEscrows).value : null;
      return Theme(
        data: AppTheme.light,
        child: Builder(
          builder: (context) => _accepted(context, offers, escrows ?? const {}),
        ),
      );
    }
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final offers = ref.watch(_offers);
    final escrows = offers.value?.rows.any(_isAccepted) == true
        ? ref.watch(_acceptedEscrows).value ?? const <String, _LinkedEscrow>{}
        : const <String, _LinkedEscrow>{};
    return Scaffold(
      backgroundColor: dark ? const Color(0xFF141414) : const Color(0xFFF8F7F4),
      appBar: DgeAppBar(
        title: 'Negotiations',
        backgroundColor: dark ? const Color(0xFF1D1D1D) : Colors.white,
        actions: [
          if (widget.onBrowseJobs case final browse?)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: FilledButton.icon(
                onPressed: browse,
                style: _negotiationActionStyle().copyWith(
                  minimumSize: const WidgetStatePropertyAll(Size(0, 34)),
                  padding: const WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 12),
                  ),
                  textStyle: const WidgetStatePropertyAll(
                    TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: const WidgetStatePropertyAll(StadiumBorder()),
                ),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Apply Job'),
              ),
            ),
        ],
      ),
      bottomNavigationBar: widget.navigation,
      body: offers.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) =>
            WorkspaceError(error, () => ref.invalidate(_offers)),
        data: (result) {
          final incoming = result.rows
              .where((row) => _direction(row, result.user) == 'incoming')
              .toList();
          final outgoing = result.rows
              .where((row) => _direction(row, result.user) == 'outgoing')
              .toList();
          final rows = _filter == _OfferFilter.incoming ? incoming : outgoing;
          final activeValue = outgoing
              .where(
                (row) => const {
                  'pending',
                  'countered',
                }.contains(field(row, 'status')?.toLowerCase()),
              )
              .fold(
                0,
                (total, row) =>
                    total +
                    switch (row['proposed_price_cents']) {
                      final int cents => cents,
                      _ => 0,
                    },
              );
          final accepted = [...incoming, ...outgoing].where(_isAccepted).length;
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(_acceptedEscrows);
              ref.invalidate(_offers);
              try {
                await ref.read(_offers.future);
              } on WorkspaceFailure {
                // The provider exposes the failure and retry action.
              }
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Track active offers & agreements',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                JobCardSurface(
                  child: IntrinsicHeight(
                    child: Row(
                      spacing: 8,
                      children: [
                        _NegotiationMetric(
                          label: 'Active proposals',
                          value: _negotiationAmount(context, activeValue),
                        ),
                        _NegotiationMetricDivider(dark: dark),
                        _NegotiationMetric(
                          label: 'Incoming offers',
                          value: '${incoming.length}',
                        ),
                        _NegotiationMetricDivider(dark: dark),
                        _NegotiationMetric(
                          label: 'Completed deals',
                          value: '$accepted',
                        ),
                      ],
                    ),
                  ),
                ),
                _NegotiationTabs(
                  selected: _filter,
                  outgoing: outgoing.length,
                  incoming: incoming.length,
                  onSelected: _selectFilter,
                ),
                const SizedBox(height: 8),
                if (_busy) const LinearProgressIndicator(),
                if (rows.isEmpty)
                  JobCardSurface(
                    child: Column(
                      spacing: 8,
                      children: [
                        const Icon(
                          Icons.handshake_outlined,
                          color: dgeGold,
                          size: 34,
                        ),
                        Text(
                          _filter == _OfferFilter.incoming
                              ? 'No Incoming Offers'
                              : 'No Outgoing Negotiations',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium,
                        ),
                        if (_filter == _OfferFilter.outgoing &&
                            widget.onBrowseJobs != null)
                          FilledButton.icon(
                            onPressed: widget.onBrowseJobs,
                            style: FilledButton.styleFrom(
                              backgroundColor: dark
                                  ? dgeGold.withValues(alpha: .18)
                                  : const Color(0xFFFDF6E3),
                              foregroundColor: dark
                                  ? const Color(0xFFF3D786)
                                  : const Color(0xFF92660A),
                            ),
                            iconAlignment: IconAlignment.end,
                            icon: const Icon(Icons.arrow_forward, size: 16),
                            label: const Text('Browse Open Jobs'),
                          ),
                      ],
                    ),
                  ),
                for (final row in rows)
                  _offerCard(
                    context,
                    row,
                    result.user,
                    escrows[field(row, 'id')],
                  ),
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 6,
                    children: [
                      Icon(Icons.lock_outline, color: dgeGold, size: 16),
                      Flexible(
                        child: Text(
                          'Platform Escrow protects eligible agreements',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _offerCard(
    BuildContext context,
    WorkspaceRow row,
    String? user,
    _LinkedEscrow? escrow,
  ) {
    final title = _title(row);
    final theme = Theme.of(context);
    final date = _offerDate(row)?.toLocal();
    final format = MaterialLocalizations.of(context);
    final footer = [
      ?_paymentLabel(row),
      if (date != null)
        '${format.formatShortMonthDay(date)}, ${format.formatYear(date)}',
    ];
    void open() => _open(context, ref, row, user, title: title, escrow: escrow);
    return JobCardSurface(
      onTap: _busy ? null : open,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
              Flexible(
                child: Align(
                  alignment: AlignmentDirectional.topEnd,
                  child: _OfferStatus(field(row, 'status')),
                ),
              ),
            ],
          ),
          Text(
            _negotiationAmount(context, row['proposed_price_cents']),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if (field(row, 'message') case final note?
              when note.trim().isNotEmpty)
            JobCardNote(text: note),
          if (footer.isNotEmpty)
            Divider(
              height: 1,
              thickness: 1,
              color: theme.brightness == Brightness.dark
                  ? const Color(0xFF393733)
                  : const Color(0xFFF1EFEA),
            ),
          Row(
            children: [
              Expanded(
                child: Text(
                  footer.join(' • '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              IconButton(
                onPressed: _busy ? null : open,
                tooltip: 'Negotiation details',
                icon: const Icon(Icons.chevron_right, color: dgeGold),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _accepted(
    BuildContext context,
    AsyncValue<_OfferFeed> offers,
    Map<String, _LinkedEscrow> escrows,
  ) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F7F4),
      appBar: const DgeAppBar(
        title: 'Accepted Requests',
        backgroundColor: Colors.white,
        bottomBorderColor: Color(0xFFECE8E1),
      ),
      body: offers.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) =>
            WorkspaceError(error, () => ref.invalidate(_offers)),
        data: (result) {
          final rows = result.rows.where(_isAccepted).toList()
            ..sort(
              (a, b) => (_offerDate(b)?.millisecondsSinceEpoch ?? 0).compareTo(
                _offerDate(a)?.millisecondsSinceEpoch ?? 0,
              ),
            );
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(_acceptedEscrows);
              try {
                ref.invalidate(_offers);
                await ref.read(_offers.future);
              } on WorkspaceFailure {
                // The screen provides a retry action.
              }
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (rows.isEmpty)
                  const ListTile(
                    leading: Icon(Icons.handshake_outlined),
                    title: Text('No accepted requests yet.'),
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      'RECENT',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: const Color(0xFF6B7280),
                        letterSpacing: .65,
                      ),
                    ),
                  ),
                  for (final row in rows)
                    _acceptedCard(context, row, result.user, escrows),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _acceptedCard(
    BuildContext context,
    WorkspaceRow row,
    String? viewer,
    Map<String, _LinkedEscrow> escrows,
  ) {
    final direction = _direction(row, viewer);
    final participant = viewer == null ? null : _counterparty(row, direction);
    final otherId = field(
      row,
      direction == 'incoming' ? 'initiator_id' : 'receiver_id',
    );
    final owner = field(objectField(row, 'services'), 'user_id');
    final role = owner == null || otherId == null
        ? (direction == 'incoming' ? 'From' : 'To')
        : (owner == otherId ? 'Provider' : 'Client');
    final date = _offerDate(row)?.toLocal();
    final format = MaterialLocalizations.of(context);
    final dateLabel = date == null
        ? null
        : [
            format.formatShortMonthDay(date),
            format.formatTimeOfDay(TimeOfDay.fromDateTime(date)),
          ].join(', ');
    final escrowId = escrows[field(row, 'id')]?.id;
    final title = _title(row);
    final theme = Theme.of(context);
    final amount = row['proposed_price_cents'];
    return JobCardSurface(
      onTap: _busy
          ? null
          : escrowId != null
          ? () => openJobContractDetails(context, escrowId)
          : () => _open(context, ref, row, viewer, title: title),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF18181B),
                  ),
                ),
              ),
              const Flexible(
                flex: 2,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: _AcceptedBadge(),
                ),
              ),
            ],
          ),
          if (amount is int && amount >= 0)
            Text(
              _negotiationAmount(context, amount),
              style: theme.textTheme.titleSmall?.copyWith(
                color: const Color(0xFF18181B),
              ),
            ),
          if (participant != null || date != null)
            JobCardMetadata(
              name: participant,
              role: role,
              date: dateLabel,
              solidGoldAvatar: true,
            ),
          const Divider(height: 1, color: Color(0xFFECE8E1)),
          Row(
            children: [
              Expanded(
                child: Text(
                  escrowId == null
                      ? 'View Request Details'
                      : 'View Job Details',
                  style: theme.textTheme.labelLarge?.copyWith(color: dgeGold),
                ),
              ),
              const Icon(Icons.chevron_right, color: dgeGold, size: 20),
            ],
          ),
        ],
      ),
    );
  }
}

bool _isAccepted(WorkspaceRow row) =>
    field(row, 'status')?.toLowerCase() == 'accepted';

DateTime? _offerDate(WorkspaceRow row) =>
    DateTime.tryParse(field(row, 'updated_at') ?? '') ??
    DateTime.tryParse(field(row, 'created_at') ?? '');

class _AcceptedBadge extends StatelessWidget {
  const _AcceptedBadge();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const ShapeDecoration(
      color: Color(0xFFECFDF5),
      shape: StadiumBorder(),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Row(
        spacing: 4,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_rounded, size: 14, color: Color(0xFF047857)),
          Flexible(
            child: Text(
              'Accepted',
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: const Color(0xFF047857)),
            ),
          ),
        ],
      ),
    ),
  );
}

class _OfferStatus extends StatelessWidget {
  const _OfferStatus(this.status);

  final String? status;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final normalized = status?.toLowerCase();
    if (normalized == 'accepted') return const _AcceptedBadge();
    final (background, foreground) = switch (normalized) {
      'rejected' => (colors.errorContainer, colors.onErrorContainer),
      'pending' => (dgeGold, Colors.white),
      _ => (colors.surfaceContainerHighest, colors.onSurface),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Text(
            workspaceStatus(normalized),
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: foreground),
          ),
        ),
      ),
    );
  }
}

String _negotiationAmount(BuildContext context, Object? cents) {
  if (cents is! int) return 'Amount unavailable';
  final amount = cents.abs();
  final whole = MaterialLocalizations.of(context).formatDecimal(amount ~/ 100);
  final fraction = (amount % 100).toString().padLeft(2, '0');
  return 'NGN ${cents < 0 ? '−' : ''}$whole.$fraction';
}

String? _paymentLabel(WorkspaceRow row) =>
    switch (field(row, 'payment_method')) {
      'platform' => 'Platform Escrow',
      'cash' => 'Offline cash',
      final String method => workspaceStatus(method),
      null => null,
    };

ButtonStyle _negotiationActionStyle() => FilledButton.styleFrom(
  backgroundColor: dgeGold,
  foregroundColor: Colors.white,
  minimumSize: const Size(0, 48),
  padding: const EdgeInsets.symmetric(horizontal: 10),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
);

class _NegotiationMetric extends StatelessWidget {
  const _NegotiationMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        spacing: 4,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall,
            textAlign: TextAlign.center,
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: theme.textTheme.titleSmall?.copyWith(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NegotiationMetricDivider extends StatelessWidget {
  const _NegotiationMetricDivider({required this.dark});

  final bool dark;

  @override
  Widget build(BuildContext context) => VerticalDivider(
    width: 1,
    thickness: 1,
    color: dark ? const Color(0xFF393733) : const Color(0xFFF1EFEA),
  );
}

class _NegotiationTabs extends StatelessWidget {
  const _NegotiationTabs({
    required this.selected,
    required this.outgoing,
    required this.incoming,
    required this.onSelected,
  });

  final _OfferFilter selected;
  final int outgoing;
  final int incoming;
  final ValueChanged<_OfferFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF302D27) : const Color(0xFFEFECE6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Stack(
          children: [
            Positioned.fill(
              child: AnimatedAlign(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                alignment: selected == _OfferFilter.outgoing
                    ? AlignmentDirectional.centerStart
                    : AlignmentDirectional.centerEnd,
                child: FractionallySizedBox(
                  widthFactor: .5,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: dgeGold,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (final (filter, label) in [
                  (_OfferFilter.outgoing, 'Outgoing Proposals ($outgoing)'),
                  (_OfferFilter.incoming, 'Incoming Offers ($incoming)'),
                ])
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: selected == filter,
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          onTap: () => onSelected(filter),
                          borderRadius: BorderRadius.circular(8),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 40),
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    label,
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: selected == filter
                                              ? Colors.white
                                              : theme
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                        ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _NegotiationProgress extends StatelessWidget {
  const _NegotiationProgress({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final halo = Color.alphaBlend(dgeGold.withValues(alpha: .18), Colors.white);
    const pending = Color(0xFFECE8E1);

    Widget connector(int between) {
      if (between < 0 || between > 1) {
        return const Expanded(child: SizedBox.shrink());
      }
      return Expanded(
        child: Divider(
          height: 2,
          thickness: 2,
          color: between == 0 || active ? dgeGold : pending,
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, label) in [
          'Submitted',
          'Accepted',
          'Active',
        ].indexed)
          Expanded(
            child: Semantics(
              label: switch (index) {
                2 => '$label, ${active ? 'current stage' : 'upcoming'}',
                _ => '$label, complete',
              },
              excludeSemantics: true,
              child: Column(
                spacing: 6,
                children: [
                  Row(
                    children: [
                      connector(index - 1),
                      SizedBox.square(
                        dimension: 16,
                        child: Center(
                          child: index < 2
                              ? const CircleAvatar(
                                  radius: 6,
                                  backgroundColor: dgeGold,
                                  child: Icon(
                                    Icons.check,
                                    size: 9,
                                    color: Colors.white,
                                  ),
                                )
                              : active
                              ? CircleAvatar(
                                  radius: 8,
                                  backgroundColor: halo,
                                  child: const CircleAvatar(
                                    radius: 4,
                                    backgroundColor: dgeGold,
                                  ),
                                )
                              : const CircleAvatar(
                                  radius: 6,
                                  backgroundColor: pending,
                                ),
                        ),
                      ),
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
    );
  }
}
