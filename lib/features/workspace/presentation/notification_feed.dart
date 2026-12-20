import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../auth/presentation/auth_controller.dart';
import '../data/notification_socket.dart';
import '../data/ride_socket.dart';
import '../data/workspace_api.dart';
import 'workspace_ui.dart';

export '../data/notification_socket.dart' show AccountNotification;

final StreamProvider<NotificationSocketEvent> notificationSocketProvider =
    StreamProvider.autoDispose<NotificationSocketEvent>((ref) {
      final token = ref.watch(
        authControllerProvider.select((state) => state.session?.accessToken),
      );
      if (token == null) return const Stream.empty();
      final uri = rideSocketUri(
        ref.watch(workspaceApiProvider).apiBaseUrl,
        token,
        websocketBase: const String.fromEnvironment('DGE_WS_BASE_URL'),
      );
      return uri == null ? const Stream.empty() : watchNotificationSocket(uri);
    }, retry: (_, _) => null);

final AsyncNotifierProvider<NotificationFeed, List<AccountNotification>>
notificationFeedProvider =
    AsyncNotifierProvider.autoDispose<
      NotificationFeed,
      List<AccountNotification>
    >(NotificationFeed.new, retry: (_, _) => null);

class NotificationFeed extends AsyncNotifier<List<AccountNotification>> {
  static const _path = 'notifications/notifications/';

  WorkspaceApi? _api;
  int _revision = 0;
  bool _socketHasConnected = false;
  final _pending = <String, AccountNotification>{};
  final _deleted = <String>{};

  @override
  Future<List<AccountNotification>> build() async {
    final api = ref.watch(workspaceApiProvider);
    if (!identical(api, _api)) {
      _api = api;
      _socketHasConnected = false;
      _pending.clear();
      _deleted.clear();
    }
    final revision = ++_revision;
    final alreadyPending = _pending.keys.toSet();
    ref.listen(notificationSocketProvider, (_, next) {
      if (next case AsyncData(:final value)) {
        if (value.notification case final item?) {
          _receive(item);
        } else {
          final shouldReconcile = _socketHasConnected || !state.isLoading;
          _socketHasConnected = true;
          // Reconcile records missed while the personal connection was down.
          if (shouldReconcile) ref.invalidateSelf();
        }
      }
    });
    final lifecycle = AppLifecycleListener(onResume: ref.invalidateSelf);
    ref.onDispose(lifecycle.dispose);
    try {
      final rows = await api.list(_path);
      final byId = <String, AccountNotification>{};
      for (final row in rows) {
        if (parseAccountNotification(row) case final item?) {
          byId.putIfAbsent(item.id, () => item);
        }
      }
      if (ref.mounted && revision == _revision) {
        // A snapshot requested before a push might not contain its row yet.
        _pending.removeWhere(
          (id, _) => alreadyPending.contains(id) || byId.containsKey(id),
        );
        byId.addAll(_pending);
      }
      return _newestFirst(byId.values);
    } finally {
      if (ref.mounted && revision == _revision) {
        final refresh = Timer.periodic(const Duration(seconds: 10), (_) {
          final lifecycle = WidgetsBinding.instance.lifecycleState;
          if (lifecycle == null || lifecycle == AppLifecycleState.resumed) {
            ref.invalidateSelf();
          }
        });
        ref.onDispose(refresh.cancel);
      }
    }
  }

  void _receive(AccountNotification item) {
    final rows = state.isReloading
        ? const <AccountNotification>[]
        : state.value ?? const <AccountNotification>[];
    if (_deleted.contains(item.id) ||
        _pending.containsKey(item.id) ||
        rows.any((row) => row.id == item.id)) {
      return;
    }
    _pending[item.id] = item;
    state = AsyncData(_newestFirst([...rows, item]));
  }

  List<AccountNotification> _newestFirst(Iterable<AccountNotification> rows) =>
      rows.toList()..sort((a, b) {
        final time = (b.createdAt?.millisecondsSinceEpoch ?? 0).compareTo(
          a.createdAt?.millisecondsSinceEpoch ?? 0,
        );
        return time == 0 ? a.id.compareTo(b.id) : time;
      });

  Future<void> markRead(String id) => _update(id, delete: false);

  Future<void> remove(String id) => _update(id, delete: true);

  Future<void> _update(String id, {required bool delete}) async {
    if (state.isReloading) return;
    final item = state.value?.where((row) => row.id == id).firstOrNull;
    if (item == null || (!delete && item.read)) return;
    final api = ref.read(workspaceApiProvider);
    await api.write(
      '$_path${Uri.encodeComponent(id)}${delete ? '' : '/read'}',
      method: delete ? 'DELETE' : 'PUT',
    );
    if (!ref.mounted || !identical(api, ref.read(workspaceApiProvider))) return;
    _pending.remove(id);
    if (delete) {
      _deleted.add(id);
      if (_deleted.length > 100) _deleted.remove(_deleted.first);
    }
    state = AsyncData([
      for (final row in state.value ?? const <AccountNotification>[])
        if (row.id != id)
          row
        else if (!delete)
          (
            id: row.id,
            message: row.message,
            type: row.type,
            read: true,
            createdAt: row.createdAt,
          ),
    ]);
    // Drop any older in-flight snapshot that might restore an unread item.
    ref.invalidateSelf();
  }
}
