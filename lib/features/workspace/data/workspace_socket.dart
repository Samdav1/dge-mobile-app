import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

Stream<T> watchWorkspaceSocket<T>(
  Uri uri, {
  required T? Function(Object?) decode,
  String? room,
  T? onConnected,
  void Function(void Function(Map<String, Object?>)? send)? onSenderChanged,
}) {
  late final StreamController<T> result;
  WebSocketChannel? socket;
  StreamSubscription<dynamic>? subscription;
  Timer? retry;
  Timer? handshakeTimeout;
  var delay = 3;
  var disposed = false;

  Future<void> close(WebSocketChannel channel) async {
    try {
      await channel.sink.close();
    } on Exception {
      // Closing a failed or disconnected socket can itself fail.
    }
  }

  void disconnect(WebSocketChannel channel) {
    if (!identical(socket, channel)) return;
    socket = null;
    onSenderChanged?.call(null);
    handshakeTimeout?.cancel();
    unawaited(subscription?.cancel());
    subscription = null;
    unawaited(close(channel));
  }

  Future<void> connect() async {
    if (disposed) return;
    final channel = WebSocketChannel.connect(uri);
    socket = channel;

    void reconnect() {
      if (!identical(socket, channel) || disposed) return;
      disconnect(channel);
      retry = Timer(Duration(seconds: delay), () => unawaited(connect()));
      delay = (delay * 2).clamp(3, 30);
    }

    subscription = channel.stream.listen(
      (Object? message) {
        if (disposed || !identical(socket, channel)) return;
        final event = decode(message);
        if (event != null) {
          delay = 3;
          result.add(event);
        }
      },
      onError: (Object _, StackTrace _) => reconnect(),
      onDone: reconnect,
    );
    handshakeTimeout = Timer(const Duration(seconds: 10), reconnect);
    try {
      await channel.ready;
      if (disposed || !identical(socket, channel)) return;
      handshakeTimeout?.cancel();
      if (room != null) {
        channel.sink.add(
          jsonEncode({'action': 'join', 'conversation_id': room}),
        );
      }
      onSenderChanged?.call((data) => channel.sink.add(jsonEncode(data)));
      if (onConnected != null) result.add(onConnected);
    } on Exception {
      reconnect();
    }
  }

  result = StreamController<T>(
    onListen: () => unawaited(connect()),
    onCancel: () {
      disposed = true;
      retry?.cancel();
      if (socket case final channel?) disconnect(channel);
    },
  );
  return result.stream;
}
