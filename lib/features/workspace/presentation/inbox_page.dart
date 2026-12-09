import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart'
    show FutureProviderFamily, StreamProviderFamily;
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/dge_app_bar.dart';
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

final FutureProviderFamily<String?, String> _chatPartnerName = FutureProvider
    .autoDispose
    .family<String?, String>((ref, id) async {
      final api = ref.watch(workspaceApiProvider);
      final viewer = await ref.watch(_viewer.future);
      if (viewer == null) return null;
      final participants = await api.list(
        'conversations/get_conversation_participant/${Uri.encodeComponent(id)}',
      );
      for (final participant in participants) {
        final userId = field(participant, 'user_id');
        final username = field(participant, 'username')?.trim();
        if (userId != null &&
            userId != viewer &&
            username != null &&
            username.isNotEmpty) {
          return username;
        }
      }
      return null;
    }, retry: (_, _) => null);

String _chatName(String? title, String? partner) {
  if (partner != null) return partner;
  final label = title?.trim();
  if (label == null ||
      label.isEmpty ||
      const {
        'conversation',
        'new conversation',
      }.contains(label.toLowerCase())) {
    return 'Messages';
  }
  return label;
}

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

final FutureProviderFamily<WorkspaceRow?, String> _lastMessage = FutureProvider
    .autoDispose
    .family<WorkspaceRow?, String>(
      (ref, id) => ref
          .watch(workspaceApiProvider)
          .readOptional('messages/messages/single/${Uri.encodeComponent(id)}'),
      retry: (_, _) => null,
    );

enum _InboxFilter {
  all('All Messages'),
  unread('Unread'),
  jobs('Jobs & Escrow'),
  rides('Rides');

  _InboxFilter(this.label);

  final String label;
}

class WorkspaceInbox extends ConsumerStatefulWidget {
  const WorkspaceInbox({super.key});

  @override
  ConsumerState<WorkspaceInbox> createState() => _WorkspaceInboxState();
}

class _WorkspaceInboxState extends ConsumerState<WorkspaceInbox> {
  final _unread = <String>{};
  final _openedThreads = <String>{};
  String? _room;
  String _search = '';
  _InboxFilter _filter = _InboxFilter.all;
  Timer? _refresh;
  bool _refreshList = false;
  String? _refreshRoom;

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  Future<void> _open(WorkspaceRow row) async {
    final id = field(row, 'id');
    if (id == null || _room != null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _room = id;
      _unread.remove(id);
      _openedThreads.add(id);
    });
    try {
      await WorkspaceConversation.open(
        context,
        id: id,
        title: _chatName(field(row, 'title'), null),
        showPartnerName: field(row, 'type') == 'private',
        metadata: objectField(row, 'metadataInfo'),
        online: row['online'] == true,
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

  bool _matchesFilter(WorkspaceRow row) {
    final metadata = objectField(row, 'metadataInfo');
    return switch (_filter) {
      _InboxFilter.all => true,
      _InboxFilter.unread => _isUnread(row),
      _InboxFilter.jobs =>
        field(metadata, 'negotiation_id') != null ||
            field(metadata, 'contract_id') != null ||
            field(metadata, 'contract_title') != null ||
            field(metadata, 'escrow_id') != null ||
            field(metadata, 'job_id') != null ||
            field(metadata, 'context') == 'negotiation',
      _InboxFilter.rides =>
        field(metadata, 'ride_id') != null ||
            field(metadata, 'trip_id') != null,
    };
  }

  bool _matchesSearch(WorkspaceRow row) {
    if (_search.isEmpty) return true;
    final id = field(row, 'id');
    final partner = id != null && field(row, 'type') == 'private'
        ? ref.watch(_chatPartnerName(id)).value
        : null;
    return _chatName(
      field(row, 'title'),
      partner,
    ).toLowerCase().contains(_search);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(_viewer);
    final socket = _socket(_room);
    ref.listen(socket, (_, state) {
      if (state case AsyncData(:final value)) _event(value);
    });
    final online = ref.watch(socket.select((value) => value.hasValue));
    final state = ref.watch(_conversations);
    final rows = _uniqueRows(state.value ?? const []);
    final matching = rows.where(_matchesFilter).where(_matchesSearch).toList();
    final theme = Theme.of(context);
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(_conversations);
        try {
          await ref.read(_conversations.future);
        } on WorkspaceFailure {
          // The screen displays the retry action.
        }
      },
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Row(
                    spacing: 8,
                    children: [
                      Text('Inbox', style: theme.textTheme.headlineSmall),
                      if (online)
                        DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: const StadiumBorder(),
                            color: _presenceColor(context)
                                .withValues(alpha: .13),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            child: Text(
                              '● Online',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: _presenceColor(context),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  SearchBar(
                    hintText: 'Search conversations',
                    leading: const Icon(Icons.search, size: 20),
                    backgroundColor: WidgetStatePropertyAll(
                      _chatSurface(context),
                    ),
                    constraints: const BoxConstraints(minHeight: 44),
                    onChanged: (value) =>
                        setState(() => _search = value.trim().toLowerCase()),
                    elevation: const WidgetStatePropertyAll(0),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 6,
                      children: [
                        for (final filter in _InboxFilter.values)
                          ChoiceChip(
                            label: Text(
                              filter == _InboxFilter.all && rows.isNotEmpty
                                  ? '${filter.label} (${rows.length})'
                                  : filter.label,
                            ),
                            selected: _filter == filter,
                            selectedColor: dgeGold,
                            backgroundColor: _chatSurface(context),
                            showCheckmark: false,
                            labelStyle: theme.textTheme.labelMedium?.copyWith(
                              color: _filter == filter ? Colors.white : null,
                            ),
                            shape: const StadiumBorder(),
                            side: BorderSide(
                              color: theme.dividerColor.withValues(alpha: .18),
                            ),
                            onSelected: (_) => setState(() => _filter = filter),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (state.isLoading && !state.hasValue)
            const SliverToBoxAdapter(
              child: Center(child: CircularProgressIndicator()),
            )
          else if (state.error case final error?)
            SliverToBoxAdapter(
              child: WorkspaceError(
                error,
                () => ref.invalidate(_conversations),
              ),
            )
          else if (matching.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  spacing: 8,
                  children: [
                    const Icon(Icons.forum_outlined, color: dgeGold, size: 36),
                    Text(
                      rows.isEmpty
                          ? 'No conversations yet.'
                          : 'No matching conversations.',
                    ),
                  ],
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              sliver: SliverList.builder(
                itemCount: matching.length,
                itemBuilder: (context, index) {
                  final row = matching[index];
                  return _ConversationTile(
                    row: row,
                    unread: _isUnread(row),
                    onTap: () => _open(row),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

Color _presenceColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF6EE7B7)
    : const Color(0xFF047857);

class _ConversationTile extends ConsumerWidget {
  const _ConversationTile({
    required this.row,
    required this.unread,
    required this.onTap,
  });

  final WorkspaceRow row;
  final bool unread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = field(row, 'id');
    final type = field(row, 'type');
    final partner = id != null && type == 'private'
        ? ref.watch(_chatPartnerName(id)).value
        : null;
    final title = _chatName(field(row, 'title'), partner);
    final messageId = field(row, 'last_message_id');
    final message =
        objectField(row, 'last_message') ??
        objectField(row, 'lastMessage') ??
        (messageId == null ? null : ref.watch(_lastMessage(messageId)).value);
    final content = switch (field(message, 'content_type')) {
      'image' => 'Photo',
      'video' => 'Video',
      'file' => 'Attachment',
      _ => field(message, 'content'),
    };
    final date = message != null ? _date(message)?.toLocal() : null;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final radius = BorderRadius.circular(16);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: _chatSurface(context),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: theme.dividerColor.withValues(alpha: .12)),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              spacing: 10,
              children: [
                Stack(
                  alignment: AlignmentDirectional.bottomEnd,
                  children: [
                    _ChatAvatar(name: title, radius: 20),
                    if (row['online'] == true || unread)
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: unread ? dgeGold : _presenceColor(context),
                          border: Border.all(
                            color: _chatSurface(context),
                            width: 2,
                          ),
                        ),
                      ),
                  ],
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Row(
                        spacing: 6,
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (type != null)
                            DecoratedBox(
                              decoration: ShapeDecoration(
                                shape: const StadiumBorder(),
                                color: _chatInset(context),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 3,
                                ),
                                child: Text(
                                  workspaceStatus(type),
                                  style: theme.textTheme.labelSmall,
                                ),
                              ),
                            ),
                        ],
                      ),
                      Text(
                        content ?? 'Open conversation',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 4,
                  children: [
                    if (date != null)
                      Text(
                        MaterialLocalizations.of(context)
                            .formatTimeOfDay(TimeOfDay.fromDateTime(date)),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    Icon(
                      Icons.chevron_right,
                      color: muted,
                      size: 18,
                      semanticLabel: unread ? 'Unread' : null,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class WorkspaceConversation extends ConsumerStatefulWidget {
  const WorkspaceConversation({
    required this.id,
    required this.title,
    this.metadata,
    this.showPartnerName = false,
    this.online = false,
    this.listenForUpdates = false,
    super.key,
  });

  final String id;
  final String title;
  final WorkspaceRow? metadata;
  final bool showPartnerName;
  final bool online;
  final bool listenForUpdates;

  static Future<void> open(
    BuildContext context, {
    required String id,
    required String title,
    WorkspaceRow? metadata,
    bool showPartnerName = false,
    bool online = false,
    bool listenForUpdates = false,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    barrierColor: Colors.black.withValues(alpha: .12),
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (context) {
      final keyboard = MediaQuery.viewInsetsOf(context).bottom;
      return Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: FractionallySizedBox(
          heightFactor: keyboard > 0 ? 1 : .98,
          child: Material(
            color: _chatSurface(context),
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: SizedBox(
                    width: 32,
                    height: 4,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        shape: const StadiumBorder(),
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: SafeArea(
                    top: false,
                    child: WorkspaceConversation(
                      id: id,
                      title: title,
                      metadata: metadata,
                      showPartnerName: showPartnerName,
                      online: online,
                      listenForUpdates: listenForUpdates,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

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
    FocusScope.of(context).unfocus();
    final api = ref.read(workspaceApiProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Photos, videos, and PDFs',
            extensions: ['jpg', 'jpeg', 'png', 'webp', 'mp4', 'mov', 'pdf'],
            uniformTypeIdentifiers: [
              'public.jpeg',
              'public.png',
              'org.webmproject.webp',
              'public.mpeg-4',
              'com.apple.quicktime-movie',
              'com.adobe.pdf',
            ],
          ),
        ],
      );
      if (file == null || !mounted) return;
      final length = await file.length();
      if (length == 0 || length > 20 * 1024 * 1024) {
        throw const WorkspaceFailure('Choose a non-empty file up to 20 MB.');
      }
      if (!mounted) return;
      final send = await workspaceConfirm(
        context,
        'Send attachment?',
        file.name,
      );
      if (!send ||
          !mounted ||
          !identical(api, ref.read(workspaceApiProvider))) {
        return;
      }
      await api.upload(
        'messages/messages/attachments/${Uri.encodeComponent(widget.id)}',
        fileField: 'file',
        filename: file.name,
        length: length,
        openRead: file.openRead,
      );
      if (mounted && identical(api, ref.read(workspaceApiProvider))) {
        ref.invalidate(_messages(widget.id));
        ref.invalidate(_conversations);
      }
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Could not read or upload this file.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openCall(String name) {
    FocusScope.of(context).unfocus();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      barrierColor: Colors.black.withValues(alpha: .6),
      backgroundColor: _chatSurface(context),
      builder: (_) => _VoiceCallDrawer(name: name),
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
    final theme = Theme.of(context);
    final partner = widget.showPartnerName
        ? ref.watch(_chatPartnerName(widget.id)).value
        : null;
    final title = _chatName(widget.title, partner);
    final contract = field(widget.metadata, 'contract_title');
    final negotiation =
        field(widget.metadata, 'negotiation_id') != null ||
        field(widget.metadata, 'context') == 'negotiation';
    return Column(
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 8, 8),
          child: Row(
            spacing: 8,
            children: [
              _ChatAvatar(name: title),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    if (widget.online)
                      Text(
                        '● Active now',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: _presenceColor(context),
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Voice call',
                onPressed: () => _openCall(title),
                icon: const Icon(Icons.call_outlined, color: dgeGold),
              ),
              IconButton.filledTonal(
                tooltip: 'Close conversation',
                style: IconButton.styleFrom(
                  backgroundColor: _chatInset(context),
                  foregroundColor: theme.colorScheme.onSurface,
                ),
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
        ),
        if (contract != null || negotiation)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: dgeGold.withValues(alpha: .10),
                border: Border.all(color: dgeGold.withValues(alpha: .28)),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                spacing: 8,
                children: [
                  const Icon(Icons.work_outline, color: dgeGold, size: 16),
                  Expanded(
                    child: Text(
                      contract == null
                          ? 'Linked negotiation'
                          : 'Linked contract · $contract',
                      style: theme.textTheme.labelMedium,
                    ),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: messages.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) =>
                WorkspaceError(error, () => ref.invalidate(provider)),
            data: (rows) {
              final sorted = _uniqueRows(rows)
                ..sort(
                  (a, b) => (_date(b)?.millisecondsSinceEpoch ?? 0).compareTo(
                    _date(a)?.millisecondsSinceEpoch ?? 0,
                  ),
                );
              if (sorted.isEmpty) {
                return const Center(child: Text('No messages yet.'));
              }
              return ListView.builder(
                reverse: true,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                itemCount: sorted.length,
                itemBuilder: (context, index) {
                  final row = sorted[index];
                  final date = _date(row)?.toLocal();
                  final older = index + 1 < sorted.length
                      ? _date(sorted[index + 1])?.toLocal()
                      : null;
                  return Column(
                    children: [
                      if (date != null && !DateUtils.isSameDay(date, older))
                        _ChatDate(date: date),
                      _MessageBubble(
                        row: row,
                        sentByViewer:
                            viewer != null && viewer == field(row, 'sender_id'),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: theme.dividerColor.withValues(alpha: .18)),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Row(
              spacing: 8,
              children: [
                IconButton.filledTonal(
                  tooltip: 'Attach file',
                  style: IconButton.styleFrom(
                    backgroundColor: _chatInset(context),
                    foregroundColor: theme.colorScheme.onSurface,
                  ),
                  onPressed: _busy ? null : _attach,
                  icon: const Icon(Icons.add, size: 20),
                ),
                Expanded(
                  child: TextField(
                    controller: _message,
                    enabled: !_busy,
                    maxLength: 2000,
                    textInputAction: TextInputAction.send,
                    decoration: InputDecoration(
                      hintText: 'Type a message…',
                      counterText: '',
                      filled: true,
                      fillColor: _chatInset(context),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                IconButton.filled(
                  tooltip: 'Send',
                  style: IconButton.styleFrom(
                    backgroundColor: dgeGold,
                    disabledBackgroundColor: dgeGold,
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white,
                  ),
                  onPressed: _busy ? null : _send,
                  icon: _busy
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                            semanticsLabel: 'Sending message',
                          ),
                        )
                      : const Icon(Icons.send_rounded, size: 18),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

Color _chatSurface(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF151515)
    : Colors.white;

Color _chatInset(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF272727)
    : const Color(0xFFF0F4F7);

class _ChatAvatar extends StatelessWidget {
  const _ChatAvatar({required this.name, this.radius = 20});

  final String name;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final text = name.trim();
    return CircleAvatar(
      radius: radius,
      backgroundColor: dgeGold,
      foregroundColor: Colors.white,
      child: Text(
        text.isEmpty ? '?' : text.characters.first.toUpperCase(),
        style: TextStyle(fontSize: radius * .66, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _ChatDate extends StatelessWidget {
  const _ChatDate({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: DecoratedBox(
      decoration: ShapeDecoration(
        color: _chatInset(context),
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text(
          DateUtils.isSameDay(date, DateTime.now())
              ? 'Today'
              : MaterialLocalizations.of(context).formatMediumDate(date),
          style: Theme.of(context).textTheme.labelSmall,
        ),
      ),
    ),
  );
}

class _VoiceCallDrawer extends StatelessWidget {
  const _VoiceCallDrawer({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final goldInk = dark ? const Color(0xFFF3D786) : const Color(0xFF76570D);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: dgeGold.withValues(alpha: .13),
                        shape: const StadiumBorder(),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Text(
                          'DGE Space Voice',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: goldInk,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Close voice call',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.keyboard_arrow_down),
                ),
              ],
            ),
            const SizedBox(height: 16),
            DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dgeGold.withValues(alpha: .10),
                border: Border.all(
                  color: dgeGold.withValues(alpha: .16),
                  width: 6,
                ),
              ),
              child: SizedBox.square(
                dimension: 114,
                child: Center(child: _ChatAvatar(name: name, radius: 38)),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              name,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 5),
            Text(
              'Voice calling is unavailable in this app',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                const _CallControl(label: 'Mute', icon: Icons.mic_off_outlined),
                _CallControl(
                  label: 'Close',
                  icon: Icons.call_end_rounded,
                  onPressed: () => Navigator.pop(context),
                ),
                const _CallControl(
                  label: 'Speaker',
                  icon: Icons.volume_up_outlined,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CallControl extends StatelessWidget {
  const _CallControl({required this.label, required this.icon, this.onPressed});

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: 4,
    children: [
      IconButton.filled(
        onPressed: onPressed,
        tooltip: label,
        style: IconButton.styleFrom(
          backgroundColor: const Color(0xFFD62743),
          foregroundColor: Colors.white,
          disabledBackgroundColor: _chatInset(context),
          minimumSize: const Size.square(50),
        ),
        icon: Icon(icon),
      ),
      Text(label, style: Theme.of(context).textTheme.labelSmall),
    ],
  );
}

List<WorkspaceRow> _uniqueRows(List<WorkspaceRow> rows) {
  final ids = <String>{};
  return [
    for (final row in rows)
      if (field(row, 'id') == null || ids.add(field(row, 'id')!)) row,
  ];
}

DateTime? _date(WorkspaceRow row) =>
    DateTime.tryParse(field(row, 'created_at') ?? '');

class _MessageBubble extends ConsumerWidget {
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

  Future<void> _download(
    BuildContext context,
    WorkspaceApi api,
    String id,
    String name,
  ) async {
    final bounds = context.findRenderObject();
    final origin = bounds is RenderBox && bounds.hasSize
        ? bounds.localToGlobal(Offset.zero) & bounds.size
        : null;
    try {
      final bytes = await api.downloadBytes(
        'messages/messages/attachments/${Uri.encodeComponent(id)}',
      );
      if (!context.mounted) return;
      final file = XFile.fromData(bytes, name: name);
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux) {
        final location = await getSaveLocation(suggestedName: name);
        if (location != null) await file.saveTo(location.path);
        return;
      }
      await SharePlus.instance.share(
        ShareParams(
          files: [file],
          fileNameOverrides: [name],
          sharePositionOrigin: origin,
        ),
      );
    } on Exception {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the attachment.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final foreground = sentByViewer
        ? Colors.white
        : theme.colorScheme.onSurface;
    final content = field(row, 'content') ?? '';
    final type = field(row, 'content_type') ?? 'text';
    final date = _date(row)?.toLocal();
    final fmt = MaterialLocalizations.of(context);
    final attachment = field(objectField(row, 'metadataInfo'), 'attachment_id');
    final uri = type == 'text' ? null : inboxAttachmentUrl(content);
    final footer = [
      if (date != null) fmt.formatTimeOfDay(TimeOfDay.fromDateTime(date)),
      if (field(row, 'status') case final status? when sentByViewer)
        workspaceStatus(status),
    ].join(' · ');
    return LayoutBuilder(
      builder: (context, constraints) => Align(
        alignment: sentByViewer
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: constraints.maxWidth * .82),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: sentByViewer
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              spacing: 3,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: sentByViewer ? dgeGold : _chatInset(context),
                    borderRadius: BorderRadiusDirectional.only(
                      topStart: const Radius.circular(16),
                      topEnd: const Radius.circular(16),
                      bottomStart: Radius.circular(sentByViewer ? 16 : 5),
                      bottomEnd: Radius.circular(sentByViewer ? 5 : 16),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    child: type == 'text'
                        ? SelectableText(
                            content,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: foreground,
                            ),
                          )
                        : TextButton.icon(
                            onPressed: attachment != null
                                ? () => _download(
                                    context,
                                    ref.read(workspaceApiProvider),
                                    attachment,
                                    content,
                                  )
                                : uri == null
                                ? null
                                : () => _open(context, uri),
                            style: TextButton.styleFrom(
                              foregroundColor: foreground,
                            ),
                            icon: Icon(
                              type == 'image'
                                  ? Icons.image_outlined
                                  : type == 'video'
                                  ? Icons.videocam_outlined
                                  : Icons.attach_file,
                            ),
                            label: Text(
                              attachment != null
                                  ? content
                                  : uri == null
                                  ? 'Attachment unavailable'
                                  : uri.pathSegments.lastOrNull ?? uri.host,
                            ),
                          ),
                  ),
                ),
                if (footer.isNotEmpty)
                  Text(
                    footer,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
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
