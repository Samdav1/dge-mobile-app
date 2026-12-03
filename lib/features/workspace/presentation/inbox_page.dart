import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart'
    show FutureProviderFamily, StreamProviderFamily;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../auth/presentation/auth_controller.dart';
import '../data/inbox_events.dart';
import '../data/ride_socket.dart';
import '../data/workspace_api.dart';
import '../data/workspace_socket.dart';
import 'workspace_ui.dart';

final FutureProvider<List<WorkspaceRow>> _conversations =
    FutureProvider.autoDispose<List<WorkspaceRow>>(
      (ref) =>
          ref.watch(workspaceApiProvider).list('conversations/conversations'),
      retry: (_, _) => null,
    );

final FutureProviderFamily<List<WorkspaceRow>, String> _messages =
    FutureProvider.autoDispose.family<List<WorkspaceRow>, String>(
      (ref, id) => ref
          .watch(workspaceApiProvider)
          .list('messages/messages/${Uri.encodeComponent(id)}'),
      retry: (_, _) => null,
    );

final FutureProvider<String?> _viewer = FutureProvider.autoDispose<String?>(
  (ref) async =>
      field(await ref.watch(workspaceApiProvider).read('users/me'), 'id'),
  retry: (_, _) => null,
);

final FutureProvider<List<WorkspaceRow>> _directory =
    FutureProvider.autoDispose<List<WorkspaceRow>>(
      (ref) => ref.watch(workspaceApiProvider).list('users/'),
      retry: (_, _) => null,
    );

const InboxEvent _connected = (
  conversationId: '',
  messageId: null,
  senderId: null,
);

final StreamProviderFamily<InboxEvent, String?> _socket = StreamProvider
    .autoDispose
    .family<InboxEvent, String?>((ref, room) {
      final token = ref.watch(
        authControllerProvider.select((state) => state.session?.accessToken),
      );
      if (token == null) return const Stream.empty();
      final uri = rideSocketUri(
        ref.watch(workspaceApiProvider).apiBaseUrl,
        token,
        websocketBase: const String.fromEnvironment('DGE_WS_BASE_URL'),
      );
      return uri == null
          ? const Stream.empty()
          : watchWorkspaceSocket<InboxEvent>(
              uri,
              room: room,
              decode: decodeInboxEvent,
              onConnected: _connected,
            );
    }, retry: (_, _) => null);

class WorkspaceInbox extends ConsumerStatefulWidget {
  const WorkspaceInbox({required this.actions, super.key});

  final List<Widget> actions;

  @override
  ConsumerState<WorkspaceInbox> createState() => _WorkspaceInboxState();
}

class _WorkspaceInboxState extends ConsumerState<WorkspaceInbox> {
  final _unread = <String>{};
  final _openedThreads = <String>{};
  String? _room;
  String _search = '';
  bool _onlyUnread = false;
  Timer? _refresh;
  bool _refreshList = false;
  String? _refreshRoom;

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  Future<void> _compose() async {
    final row = await workspaceDrawer<WorkspaceRow>(
      context,
      const _ComposeConversation(),
    );
    if (!mounted || row == null) return;
    ref.invalidate(_conversations);
    await _open(row);
  }

  Future<void> _open(WorkspaceRow row) async {
    final id = field(row, 'id');
    if (id == null || _room != null) return;
    setState(() {
      _room = id;
      _unread.remove(id);
      _openedThreads.add(id);
    });
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => WorkspaceConversation(
            id: id,
            title: field(row, 'title') ?? 'Messages',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _room = null);
    }
  }

  void _event(InboxEvent event) {
    final id = event.conversationId;
    final viewer = ref.read(_viewer).value;
    if (id.isNotEmpty &&
        id != _room &&
        event.senderId != null &&
        viewer != null &&
        event.senderId != viewer) {
      setState(() {
        _unread.add(id);
        _openedThreads.remove(id);
      });
    }
    if (id.isEmpty || id == _room) _refreshRoom = _room;
    _refreshList = true;
    _refresh ??= Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      if (_refreshList) ref.invalidate(_conversations);
      if (_refreshRoom case final room?) ref.invalidate(_messages(room));
      _refresh = null;
      _refreshRoom = null;
      _refreshList = false;
    });
  }

  bool _isUnread(WorkspaceRow row) {
    final id = field(row, 'id');
    final count = row['unread_count'];
    return _unread.contains(id) ||
        (!_openedThreads.contains(id) && count is int && count > 0);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(_viewer);
    ref.listen(_socket(_room), (_, state) {
      if (state case AsyncData(:final value)) _event(value);
    });
    return ref
        .watch(_conversations)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) =>
              WorkspaceError(error, () => ref.invalidate(_conversations)),
          data: (rows) {
            final matching = rows.where(
              (row) =>
                  (!_onlyUnread || _isUnread(row)) &&
                  (field(row, 'title') ?? 'Conversation')
                      .toLowerCase()
                      .contains(_search),
            );
            return RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(_conversations);
                try {
                  await ref.read(_conversations.future);
                } on WorkspaceFailure {
                  // The screen displays the retry action.
                }
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  FilledButton.icon(
                    onPressed: _compose,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('New Conversation'),
                  ),
                  const SizedBox(height: 12),
                  SearchBar(
                    hintText: 'Search conversations',
                    leading: const Icon(Icons.search),
                    onChanged: (value) =>
                        setState(() => _search = value.trim().toLowerCase()),
                    elevation: const WidgetStatePropertyAll(0),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('All Messages'),
                        selected: !_onlyUnread,
                        onSelected: (_) => setState(() => _onlyUnread = false),
                      ),
                      ChoiceChip(
                        label: const Text('Unread'),
                        selected: _onlyUnread,
                        onSelected: (_) => setState(() => _onlyUnread = true),
                      ),
                    ],
                  ),
                  for (final row in matching)
                    Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          child: Icon(
                            _isUnread(row)
                                ? Icons.mark_chat_unread
                                : Icons.chat_bubble_outline,
                          ),
                        ),
                        title: Text(field(row, 'title') ?? 'Conversation'),
                        subtitle: Text(workspaceStatus(field(row, 'type'))),
                        trailing: _isUnread(row)
                            ? const Chip(label: Text('Unread'))
                            : const Icon(Icons.chevron_right),
                        onTap: () => _open(row),
                      ),
                    ),
                  if (matching.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Column(
                        children: [
                          const Icon(Icons.forum_outlined, size: 38),
                          const SizedBox(height: 8),
                          Text(
                            rows.isEmpty
                                ? 'No conversations yet.'
                                : 'No matching conversations.',
                          ),
                        ],
                      ),
                    ),
                  const Divider(),
                  ...widget.actions,
                ],
              ),
            );
          },
        );
  }
}

class _ComposeConversation extends ConsumerStatefulWidget {
  const _ComposeConversation();

  @override
  ConsumerState<_ComposeConversation> createState() =>
      _ComposeConversationState();
}

class _ComposeConversationState extends ConsumerState<_ComposeConversation> {
  final _recipient = TextEditingController();
  String _search = '';
  String? _name;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _recipient.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy) return;
    final id = _recipient.text.trim();
    if (!RegExp(r'^[a-fA-F0-9]{8}-(?:[a-fA-F0-9]{4}-){3}[a-fA-F0-9]{12}$')
        .hasMatch(id)) {
      setState(
        () => _error = 'Choose a username or enter a valid DGE user ID.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final row = await ref
          .read(workspaceApiProvider)
          .write(
            'conversations/create_conversations',
            data: {'type': 'private', 'recipient_id': id, 'title': ?_name},
          );
      if (row == null || field(row, 'id') == null) {
        throw const WorkspaceFailure('Could not open the new conversation.');
      }
      if (mounted) Navigator.pop(context, row);
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeUser = ref.watch(_viewer).value;
    return WorkspaceDrawer(
      title: 'New Conversation',
      children: [
        TextField(
          enabled: !_busy,
          decoration: const InputDecoration(
            labelText: 'Search by username',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (text) =>
              setState(() => _search = text.trim().toLowerCase()),
        ),
        if (_search.isNotEmpty)
          ref
              .watch(_directory)
              .when(
                loading: () => const LinearProgressIndicator(),
                error: (error, _) =>
                    WorkspaceError(error, () => ref.invalidate(_directory)),
                data: (rows) {
                  final results = rows
                      .where((row) {
                        final id = field(row, 'id');
                        return id != null &&
                            id != activeUser &&
                            (field(
                                  row,
                                  'username',
                                )?.toLowerCase().contains(_search) ??
                                false);
                      })
                      .take(10);
                  return Column(
                    children: [
                      if (results.isEmpty)
                        const ListTile(title: Text('No matching users.')),
                      for (final row in results)
                        ListTile(
                          leading: const Icon(Icons.person_outline),
                          title: Text(field(row, 'username')!),
                          selected: field(row, 'id') == _recipient.text,
                          onTap: _busy
                              ? null
                              : () => setState(() {
                                  _recipient.text = field(row, 'id')!;
                                  _name = field(row, 'username');
                                  _error = null;
                                }),
                        ),
                    ],
                  );
                },
              ),
        const SizedBox(height: 10),
        TextField(
          controller: _recipient,
          enabled: !_busy,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Recipient ID'),
          onChanged: (_) => setState(() => _name = null),
        ),
        if (_error case final error?)
          Semantics(liveRegion: true, child: Text(error)),
        FilledButton(
          onPressed: _busy ? null : _create,
          child: const Text('Start Conversation'),
        ),
      ],
    );
  }
}

class WorkspaceConversation extends ConsumerStatefulWidget {
  const WorkspaceConversation({
    required this.id,
    required this.title,
    this.listenForUpdates = false,
    super.key,
  });

  final String id;
  final String title;
  final bool listenForUpdates;

  @override
  ConsumerState<WorkspaceConversation> createState() => _ConversationState();
}

class _ConversationState extends ConsumerState<WorkspaceConversation> {
  final _message = TextEditingController();
  final _readAttempts = <String>{};
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _markRead(List<WorkspaceRow>? rows, String? viewer) async {
    if (rows == null || viewer == null) return;
    final api = ref.read(workspaceApiProvider);
    for (final row in rows) {
      if (!mounted || !identical(api, ref.read(workspaceApiProvider))) return;
      final id = field(row, 'id');
      final sender = field(row, 'sender_id');
      if (id == null ||
          sender == null ||
          sender == viewer ||
          field(row, 'status') == 'read' ||
          !_readAttempts.add(id)) {
        continue;
      }
      try {
        await api.write(
          'messages/messages/${Uri.encodeComponent(id)}',
          method: 'PUT',
          data: {'status': 'read'},
        );
      } on WorkspaceFailure {
        // A read receipt rejection must not prevent viewing the message.
      }
    }
  }

  Future<void> _write(String content, String type) async {
    final api = ref.read(workspaceApiProvider);
    final me = await ref.read(_viewer.future);
    if (me == null ||
        !mounted ||
        !identical(api, ref.read(workspaceApiProvider))) {
      throw const WorkspaceFailure('Your account could not be verified.');
    }
    await api.write(
      'messages/messages/',
      data: {
        'content': content,
        'content_type': type,
        'conversation_id': widget.id,
        'sender_id': me,
      },
    );
    if (mounted && identical(api, ref.read(workspaceApiProvider))) {
      ref.invalidate(_messages(widget.id));
      ref.invalidate(_conversations);
    }
  }

  Future<void> _send() async {
    final content = _message.text.trim();
    if (_busy || content.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _write(content, 'text');
      if (mounted) _message.clear();
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _attach() async {
    if (_busy) return;
    await workspaceDrawer<bool>(
      context,
      WorkspaceForm(
        title: 'Send Attachment Link',
        fields: const ['HTTPS file link'],
        button: 'Send Attachment',
        submit: (values) async {
          final uri = inboxAttachmentUrl(values['HTTPS file link']!);
          if (uri == null) {
            throw const WorkspaceFailure('Enter a valid HTTPS file link.');
          }
          final path = uri.path.toLowerCase();
          final type =
              const ['.jpg', '.jpeg', '.png', '.webp'].any(path.endsWith)
              ? 'image'
              : const ['.mp4', '.mov', '.webm'].any(path.endsWith)
              ? 'video'
              : 'file';
          await _write(uri.toString(), type);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = _messages(widget.id);
    if (widget.listenForUpdates) {
      ref.listen(_socket(widget.id), (_, state) {
        if (state case AsyncData(:final value)
            when value == _connected || value.conversationId == widget.id) {
          ref.invalidate(provider);
          ref.invalidate(_conversations);
        }
      });
    }
    final viewer = ref.watch(_viewer).value;
    final messages = ref.watch(provider);
    ref.listen(provider, (_, next) => unawaited(_markRead(next.value, viewer)));
    ref.listen(
      _viewer,
      (_, next) => unawaited(_markRead(messages.value, next.value)),
    );
    return WorkspacePage(
      title: widget.title,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: messages.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) =>
                    WorkspaceError(error, () => ref.invalidate(provider)),
                data: (rows) {
                  final sorted = [...rows]
                    ..sort(
                      (a, b) => (_date(b)?.millisecondsSinceEpoch ?? 0)
                          .compareTo(_date(a)?.millisecondsSinceEpoch ?? 0),
                    );
                  if (sorted.isEmpty) {
                    return const Center(child: Text('No messages yet.'));
                  }
                  return ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(12),
                    itemCount: sorted.length,
                    itemBuilder: (context, index) {
                      final row = sorted[index];
                      return _MessageBubble(
                        row: row,
                        sentByViewer:
                            viewer != null && viewer == field(row, 'sender_id'),
                      );
                    },
                  );
                },
              ),
            ),
            if (_error case final error?)
              Semantics(liveRegion: true, child: Text(error)),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Attach link',
                    onPressed: _busy ? null : _attach,
                    icon: const Icon(Icons.attach_file),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _message,
                      enabled: !_busy,
                      maxLength: 2000,
                      decoration: const InputDecoration(
                        hintText: 'Write a message',
                        counterText: '',
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Send',
                    onPressed: _busy ? null : _send,
                    icon: const Icon(Icons.send),
                  ),
                  IconButton(
                    tooltip: 'Refresh messages',
                    onPressed: () {
                      _readAttempts.clear();
                      ref.invalidate(provider);
                    },
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

DateTime? _date(WorkspaceRow row) =>
    DateTime.tryParse(field(row, 'created_at') ?? '');

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.row, required this.sentByViewer});

  final WorkspaceRow row;
  final bool sentByViewer;

  Future<void> _open(BuildContext context, Uri uri) async {
    final confirmed = await workspaceConfirm(
      context,
      'Open Attachment?',
      'This will open an external link on ${uri.host}.',
    );
    if (!context.mounted || !confirmed) return;
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Exception {
      // Show the same error when the platform has no URL handler.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the attachment.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final content = field(row, 'content') ?? '';
    final type = field(row, 'content_type') ?? 'text';
    final date = _date(row)?.toLocal();
    final fmt = MaterialLocalizations.of(context);
    final uri = type == 'text' ? null : inboxAttachmentUrl(content);
    return Align(
      alignment: sentByViewer ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 315),
        child: Card(
          color: sentByViewer
              ? colors.primaryContainer
              : colors.surfaceContainerHighest,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (type == 'text')
                  SelectableText(content)
                else
                  TextButton.icon(
                    onPressed: uri == null ? null : () => _open(context, uri),
                    icon: Icon(
                      type == 'image'
                          ? Icons.image_outlined
                          : type == 'video'
                          ? Icons.videocam_outlined
                          : Icons.attach_file,
                    ),
                    label: Text(
                      uri == null
                          ? 'Attachment unavailable'
                          : uri.pathSegments.lastOrNull ?? uri.host,
                    ),
                  ),
                if (date != null || sentByViewer)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      [
                        if (date != null)
                          fmt.formatTimeOfDay(TimeOfDay.fromDateTime(date)),
                        if (field(row, 'status') case final status?
                            when sentByViewer)
                          workspaceStatus(status),
                      ].join(' · '),
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
