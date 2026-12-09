import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../data/workspace_api.dart';
import 'settings_ui.dart';
import 'workspace_ui.dart';

const _ticketsPath = 'support/support-tickets/';

final FutureProvider<List<WorkspaceRow>> _tickets =
    FutureProvider.autoDispose<List<WorkspaceRow>>(
      (ref) => ref.watch(workspaceApiProvider).list(_ticketsPath),
      retry: (_, _) => null,
    );

final FutureProviderFamily<List<WorkspaceRow>, String> _ticketReplies =
    FutureProvider.autoDispose.family<List<WorkspaceRow>, String>(
      (ref, id) => ref
          .watch(workspaceApiProvider)
          .list('$_ticketsPath${Uri.encodeComponent(id)}/replies'),
      retry: (_, _) => null,
    );

bool _resolved(WorkspaceRow ticket) =>
    const {'resolved', 'closed'}.contains(field(ticket, 'status'));

class WorkspaceSupport extends ConsumerStatefulWidget {
  const WorkspaceSupport({
    this.navigation,
    this.onBookRide,
    this.onNotifications,
    super.key,
  });

  final Widget? navigation;
  final VoidCallback? onBookRide;
  final VoidCallback? onNotifications;

  @override
  ConsumerState<WorkspaceSupport> createState() => _WorkspaceSupportState();
}

class _WorkspaceSupportState extends ConsumerState<WorkspaceSupport> {
  int _filter = 0;

  Future<void> _create() async {
    final created = await workspaceDrawer<bool>(
      context,
      const _CreateTicketDrawer(),
    );
    if (!mounted || created != true) return;
    ref.invalidate(_tickets);
    setState(() => _filter = 0);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Support ticket submitted.')));
  }

  Future<void> _refresh() async {
    ref.invalidate(_tickets);
    try {
      await ref.read(_tickets.future);
    } on WorkspaceFailure {
      // The provider exposes the retry action.
    }
  }

  @override
  Widget build(BuildContext context) {
    final tickets = ref.watch(_tickets);
    final theme = Theme.of(context);
    return SettingsScaffold(
      title: 'Support',
      navigation: widget.navigation,
      onBookRide: widget.onBookRide,
      onNotifications: widget.onNotifications,
      body: SafeArea(
        bottom: widget.navigation == null,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (widget.onBookRide != null)
                          Text('Support', style: theme.textTheme.headlineSmall),
                        const Text(
                          'Get help with your DGE account and services.',
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _create,
                    style: FilledButton.styleFrom(
                      backgroundColor: dgeGold,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Create Ticket'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: 6,
                  children: [
                    for (final (index, title) in [
                      if (tickets.value case final rows?)
                        'All Tickets (${rows.length})'
                      else
                        'All Tickets',
                      'Open',
                      'Resolved',
                    ].indexed)
                      ChoiceChip(
                        label: Text(title),
                        selected: _filter == index,
                        showCheckmark: false,
                        selectedColor: dgeGold,
                        backgroundColor: settingsSurface(context),
                        side: BorderSide(
                          color: _filter == index
                              ? dgeGold
                              : settingsBorder(context),
                        ),
                        shape: const StadiumBorder(),
                        labelStyle: _filter == index
                            ? const TextStyle(color: Colors.white)
                            : null,
                        onSelected: (_) => setState(() => _filter = index),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              ...tickets.when<List<Widget>>(
                loading: () => const [
                  Center(child: CircularProgressIndicator()),
                ],
                error: (error, _) => [
                  WorkspaceError(error, () => ref.invalidate(_tickets)),
                ],
                data: (rows) {
                  final filtered = rows
                      .where(
                        (row) => switch (_filter) {
                          1 => !_resolved(row),
                          2 => _resolved(row),
                          _ => true,
                        },
                      )
                      .toList();
                  if (filtered.isEmpty) {
                    return [
                      SettingsCard(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          child: Column(
                            spacing: 9,
                            children: [
                              const CircleAvatar(
                                radius: 24,
                                backgroundColor: Color(0x24C69C2E),
                                child: Icon(
                                  Icons.confirmation_number_outlined,
                                  color: dgeGold,
                                ),
                              ),
                              Text(
                                rows.isEmpty
                                    ? 'No Ticket Yet'
                                    : 'No tickets in this view',
                                style: theme.textTheme.titleMedium,
                              ),
                              if (rows.isEmpty) ...[
                                const Text(
                                  'Create a ticket for help with a contract, '
                                  'wallet, or ride.',
                                  textAlign: TextAlign.center,
                                ),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.add, size: 17),
                                  onPressed: _create,
                                  label: const Text('Create Ticket'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ];
                  }
                  return [
                    for (final ticket in filtered)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SettingsCard(
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              Icons.confirmation_number_outlined,
                              color: dgeGold,
                            ),
                            title: Text(
                              field(ticket, 'subject') ?? 'Support Ticket',
                            ),
                            subtitle: Text(
                              workspaceStatus(field(ticket, 'status')),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => workspaceDrawer<void>(
                              context,
                              _TicketDrawer(ticket: ticket),
                            ),
                          ),
                        ),
                      ),
                  ];
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreateTicketDrawer extends ConsumerStatefulWidget {
  const _CreateTicketDrawer();

  @override
  ConsumerState<_CreateTicketDrawer> createState() =>
      _CreateTicketDrawerState();
}

class _CreateTicketDrawerState extends ConsumerState<_CreateTicketDrawer> {
  static const _categories = [
    'DGE Rides: Trip & Fare Dispute',
    'Wallet & Payments',
    'Jobs & Escrow',
    'Account & Verification',
    'Other',
  ];

  final _subject = TextEditingController();
  final _description = TextEditingController();
  String? _category;
  String? _error;
  bool _sending = false;

  @override
  void dispose() {
    _subject.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final subject = _subject.text.trim();
    final description = _description.text.trim();
    final category = _category;
    if (_sending) return;
    if (category == null || subject.isEmpty || description.isEmpty) {
      setState(
        () => _error = 'Select a category and enter a subject and description.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final api = ref.read(workspaceApiProvider);
      final userId = field(await api.read('users/me'), 'id');
      if (!mounted || !identical(api, ref.read(workspaceApiProvider))) return;
      if (userId == null) {
        throw const WorkspaceFailure('Could not verify your account.');
      }
      await api.write(
        _ticketsPath,
        data: {
          'user_id': userId,
          'subject': subject,
          'description': 'Category: $category\n\n$description',
        },
      );
      if (mounted) Navigator.pop(context, true);
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_sending,
    child: WorkspaceDrawer(
      title: 'Create Support Ticket',
      closeEnabled: !_sending,
      children: [
        const SizedBox(height: 8),
        _TicketField(
          label: 'Category',
          child: DropdownButtonFormField<String>(
            isExpanded: true,
            decoration: settingsField(context, 'Select a category'),
            items: [
              for (final category in _categories)
                DropdownMenuItem(
                  value: category,
                  child: Text(category, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _sending ? null : (value) => _category = value,
          ),
        ),
        _TicketField(
          label: 'Subject',
          child: TextField(
            controller: _subject,
            enabled: !_sending,
            textCapitalization: TextCapitalization.sentences,
            decoration: settingsField(context, 'Summarize the issue'),
          ),
        ),
        _TicketField(
          label: 'Description',
          child: TextField(
            controller: _description,
            enabled: !_sending,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: settingsField(context, 'Tell us what happened'),
          ),
        ),
        if (_error case final error?)
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        FilledButton(
          onPressed: _sending ? null : _submit,
          style: settingsGoldButton(busy: _sending),
          child: ButtonLoadingLabel(
            loading: _sending,
            label: 'Submit Support Ticket',
            icon: Icons.arrow_forward_rounded,
          ),
        ),
      ],
    ),
  );
}

class _TicketField extends StatelessWidget {
  const _TicketField({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 5,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        child,
      ],
    ),
  );
}

class _TicketDrawer extends ConsumerWidget {
  const _TicketDrawer({required this.ticket});

  final WorkspaceRow ticket;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = field(ticket, 'id');
    final theme = Theme.of(context);
    return WorkspaceDrawer(
      title: field(ticket, 'subject') ?? 'Support Ticket',
      children: [
        Text(
          workspaceStatus(field(ticket, 'status')),
          style: theme.textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        if (field(ticket, 'description') case final description?)
          SelectableText(description),
        if (id != null) ...[
          const SizedBox(height: 16),
          Text('Replies', style: theme.textTheme.titleSmall),
          ...ref
              .watch(_ticketReplies(id))
              .when<List<Widget>>(
                loading: () => const [LinearProgressIndicator()],
                error: (error, _) => [
                  WorkspaceError(
                    error,
                    () => ref.invalidate(_ticketReplies(id)),
                  ),
                ],
                data: (rows) => [
                  if (rows.isEmpty) const Text('No replies yet.'),
                  for (final row in rows)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(field(row, 'author_name') ?? 'Reply'),
                      subtitle: Text(field(row, 'message') ?? ''),
                    ),
                ],
              ),
          if (!_resolved(ticket))
            OutlinedButton(
              child: const Text('Reply'),
              onPressed: () async {
                final saved = await workspaceDrawer<bool>(
                  context,
                  WorkspaceForm(
                    title: 'Reply to Ticket',
                    fields: const ['Message'],
                    button: 'Send Reply',
                    submit: (values) async {
                      final message = values['Message']!;
                      if (message.isEmpty) {
                        throw const WorkspaceFailure('Enter a message.');
                      }
                      await ref
                          .read(workspaceApiProvider)
                          .write(
                            '$_ticketsPath${Uri.encodeComponent(id)}/replies',
                            data: {'ticket_id': id, 'message': message},
                          );
                    },
                  ),
                );
                if (context.mounted && saved == true) {
                  ref.invalidate(_ticketReplies(id));
                }
              },
            ),
        ],
      ],
    );
  }
}
