import 'dart:convert';

import 'workspace_api.dart';

typedef InboxEvent = ({
  String conversationId,
  String? messageId,
  String? senderId,
});

InboxEvent? decodeInboxEvent(Object? data) {
  if (data is! String) return null;
  Object? payload;
  try {
    payload = jsonDecode(data);
  } on FormatException {
    return null;
  }
  if (payload is! WorkspaceRow) return null;
  final envelope = payload['message'];
  final row = envelope is WorkspaceRow ? envelope : payload;
  if (row['content'] is! String) return null;

  final conversationId = row['conversation_id'] ?? payload['conversation_id'];
  if (conversationId is! String || conversationId.isEmpty) return null;
  final id = row['id'];
  final sender = row['sender_id'] ?? payload['user_id'];
  return (
    conversationId: conversationId,
    messageId: id is String && id.isNotEmpty ? id : null,
    senderId: sender is String && sender.isNotEmpty ? sender : null,
  );
}

Uri? inboxAttachmentUrl(String content) {
  final uri = Uri.tryParse(content.trim());
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri;
}
