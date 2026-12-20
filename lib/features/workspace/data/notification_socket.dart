import 'dart:convert';

import 'workspace_api.dart';
import 'workspace_socket.dart';

typedef AccountNotification = ({
  String id,
  String message,
  String type,
  bool read,
  DateTime? createdAt,
});

typedef NotificationSocketEvent = ({AccountNotification? notification});

AccountNotification? parseAccountNotification(WorkspaceRow row) {
  String? text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value : null;
  final id = text(row['id']);
  final message = text(row['message']);
  if (id == null || message == null) return null;
  final metadata = row['metadataInfo'];
  return (
    id: id,
    message: message,
    type:
        (metadata is WorkspaceRow ? text(metadata['type']) : null) ??
        text(row['type']) ??
        'general',
    read: row['is_read'] == true,
    createdAt: DateTime.tryParse(text(row['created_at']) ?? ''),
  );
}

NotificationSocketEvent? decodeNotificationEvent(Object? message) {
  if (message is! String) return null;
  try {
    if (jsonDecode(message) case {
      'action': 'notification',
      'notification': final WorkspaceRow row,
    }) {
      final notification = parseAccountNotification(row);
      if (notification != null) return (notification: notification);
    }
  } on FormatException {
    return null;
  }
  return null;
}

Stream<NotificationSocketEvent> watchNotificationSocket(Uri uri) =>
    watchWorkspaceSocket<NotificationSocketEvent>(
      uri,
      decode: decodeNotificationEvent,
      onConnected: (notification: null),
    );
