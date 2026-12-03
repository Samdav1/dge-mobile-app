import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../auth/presentation/auth_controller.dart';
import '../data/ride_socket.dart';
import '../data/workspace_api.dart';
import '../data/workspace_socket.dart';
import 'workspace_ui.dart';
import 'inbox_page.dart';

final FutureProvider<({String? user, List<WorkspaceRow> rows})> _offers =
    FutureProvider.autoDispose<({String? user, List<WorkspaceRow> rows})>((
      ref,
    ) async {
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

enum _OfferFilter { all, incoming, outgoing }

class NegotiationsPage extends ConsumerStatefulWidget {
  const NegotiationsPage({super.key});

  @override
  ConsumerState<NegotiationsPage> createState() => _NegotiationsPageState();
}

class _NegotiationsPageState extends ConsumerState<NegotiationsPage> {
  _OfferFilter _filter = _OfferFilter.all;
  var _busy = false;

  String _title(WorkspaceRow row) =>
      field(objectField(row, 'services'), 'name') ??
      (field(row, 'posted_job_id') == null ? 'Service offer' : 'Job bid');

  String? _direction(WorkspaceRow row, String? user) {
    if (user != null && user == field(row, 'receiver_id')) return 'incoming';
    if (user != null && user == field(row, 'initiator_id')) return 'outgoing';
    return field(row, 'negotiation_type');
  }

  String? _counterparty(WorkspaceRow row, String? direction) => field(
    objectField(row, direction == 'incoming' ? 'initiator' : 'receiver'),
    'username',
  );

  String _price(WorkspaceRow row) =>
      workspaceAmount(row['proposed_price_cents'], currency: 'NGN');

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
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => WorkspaceConversation(
            id: id,
            title: title,
            listenForUpdates: true,
          ),
        ),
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
    String? user,
  ) async {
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
    final update = await workspaceDrawer<String>(
      context,
      WorkspaceDrawer(
        title: status == 'accepted' ? 'Accepted Offer' : 'Offer Details',
        children: [
          Card(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: ListTile(
              leading: Icon(
                status == 'accepted'
                    ? Icons.check_circle_outline
                    : Icons.handshake_outlined,
              ),
              title: Text(_title(row)),
              subtitle: Text(
                '${status == 'accepted' ? 'Agreed' : 'Proposed'} price',
              ),
              trailing: Text(_price(row)),
            ),
          ),
          Align(alignment: Alignment.centerLeft, child: _OfferStatus(status)),

          if (_counterparty(row, direction) case final person?)
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(person),
              subtitle: Text(direction == 'incoming' ? 'From' : 'To'),
            ),
          if (field(row, 'payment_method') case final method?)
            ListTile(
              leading: const Icon(Icons.payments_outlined),
              title: Text(switch (method) {
                'platform' => 'Platform wallet',
                'cash' => 'Cash',
                _ => workspaceStatus(method),
              }),
            ),
          if (field(row, 'message') case final message?)
            Padding(padding: const EdgeInsets.all(12), child: Text(message)),
          if (canChat)
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(context, 'chat'),
              icon: const Icon(Icons.chat_bubble_outline),
              label: const Text('Message About Offer'),
            ),
          if (eligible) ...[
            FilledButton(
              onPressed: () => Navigator.pop(context, 'accepted'),
              child: const Text('Accept Offer'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(context, 'countered'),
              child: const Text('Make Counteroffer'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'rejected'),
              child: const Text('Decline Offer'),
            ),
          ],
        ],
      ),
    );
    if (!context.mounted || update == null) return;
    if (update == 'chat' && canChat) {
      await _chat(id, recipient, _title(row));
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
    final serviceOwner = field(objectField(row, 'services'), 'user_id');
    final buyerCanChoose =
        accepting &&
        (field(row, 'posted_job_id') != null ||
            (serviceOwner != null &&
                serviceOwner == initiator &&
                serviceOwner != receiver));
    final saved = await workspaceDrawer<bool>(
      context,
      WorkspaceForm(
        title: accepting ? 'Accept Offer · ${_price(row)}' : 'Decline Offer',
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
        submit: (values) async {
          await api.write(
            path,
            method: 'PATCH',
            data: {
              'status': update,
              if (buyerCanChoose)
                'payment_method': values['Payment method'] == 'Cash'
                    ? 'cash'
                    : 'platform',
            },
          );
        },
      ),
    );
    if (!context.mounted || saved != true) return;
    ref.invalidate(_offers);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(accepting ? 'Offer accepted.' : 'Offer declined.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(_offerUpdates, (_, event) {
      if (event is AsyncData<String>) ref.invalidate(_offers);
    });
    return WorkspacePage(
      title: 'Negotiations',
      body: ref
          .watch(_offers)
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) =>
                WorkspaceError(error, () => ref.invalidate(_offers)),
            data: (result) {
              final rows = result.rows.where(
                (row) =>
                    _filter == _OfferFilter.all ||
                    _direction(row, result.user) == _filter.name,
              );
              return RefreshIndicator(
                onRefresh: () async {
                  try {
                    ref.invalidate(_offers);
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
                      'Offers & Proposals',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final filter in _OfferFilter.values)
                          ChoiceChip(
                            label: Text(switch (filter) {
                              _OfferFilter.all => 'All',
                              _OfferFilter.incoming => 'Incoming Offers',
                              _OfferFilter.outgoing => 'Outgoing',
                            }),
                            selected: _filter == filter,
                            onSelected: (_) => setState(() => _filter = filter),
                          ),
                      ],
                    ),
                    if (_busy) const LinearProgressIndicator(),
                    if (rows.isEmpty)
                      ListTile(
                        leading: const Icon(Icons.handshake_outlined),
                        title: Text(switch (_filter) {
                          _OfferFilter.all => 'No negotiations yet.',
                          _OfferFilter.incoming => 'No incoming offers.',
                          _OfferFilter.outgoing => 'No outgoing proposals.',
                        }),
                      ),
                    for (final row in rows)
                      Card(
                        child: ListTile(
                          leading: Icon(
                            _direction(row, result.user) == 'incoming'
                                ? Icons.call_received
                                : Icons.call_made,
                          ),
                          title: Text(_title(row)),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_counterparty(
                                    row,
                                    _direction(row, result.user),
                                  )
                                  case final person?)
                                Text(person),
                              Text(_price(row)),
                              _OfferStatus(field(row, 'status')),
                            ],
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: _busy
                              ? null
                              : () => _open(context, ref, row, result.user),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
    );
  }
}

class _OfferStatus extends StatelessWidget {
  const _OfferStatus(this.status);

  final String? status;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final normalized = status?.toLowerCase();
    final (background, foreground) = switch (normalized) {
      'accepted' => (colors.secondaryContainer, colors.onSecondaryContainer),
      'rejected' => (colors.errorContainer, colors.onErrorContainer),
      'pending' => (colors.primaryContainer, colors.onPrimaryContainer),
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
