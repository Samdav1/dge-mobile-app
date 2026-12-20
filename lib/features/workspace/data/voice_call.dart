import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'workspace_api.dart';
import 'workspace_socket.dart';

bool get mobileVoiceCalls =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

enum VoiceCallPhase {
  preparing,
  ringing,
  incoming,
  joining,
  connected,
  reconnecting,
  finished,
}

typedef VoiceCallSignal = ({
  String action,
  String conversation,
  String channel,
  String user,
  String? name,
});

VoiceCallSignal? decodeVoiceCallSignal(Object? message) {
  if (message is! String) return null;
  try {
    final row = jsonDecode(message);
    if (row
        case {
          'action': final String action,
          'conversation_id': final String conversation,
          'channel_name': final String channel,
          'user_id': final String user,
        }
        when const {
              'call_invite',
              'call_accept',
              'call_reject',
            }.contains(action) &&
            conversation.isNotEmpty &&
            user.isNotEmpty &&
            RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(channel)) {
      return (
        action: action,
        conversation: conversation,
        channel: channel,
        user: user,
        name: row is WorkspaceRow ? _value(row, 'caller_name') : null,
      );
    }
  } on FormatException {
    return null;
  }
  return null;
}

String? _value(WorkspaceRow? row, String key) {
  final value = row?[key];
  return value is String && value.trim().isNotEmpty ? value.trim() : null;
}

class VoiceCall extends ChangeNotifier {
  VoiceCall._(
    this._peerId, {
    required this.conversation,
    required this.channel,
    required this.name,
    required this.incoming,
  }) : phase = incoming ? VoiceCallPhase.incoming : VoiceCallPhase.preparing;

  final String conversation;
  final String channel;
  final String name;
  final bool incoming;
  VoiceCallPhase phase;
  bool muted = false;
  bool speaker = false;
  String? message;
  DateTime? connectedAt;

  final _audioLevels = ValueNotifier<({double local, double remote})>((
    local: 0,
    remote: 0,
  ));
  ValueListenable<({double local, double remote})> get audioLevels =>
      _audioLevels;
  Timer? _remoteSilence;

  String? _peerId;
  String? _sessionId;
  bool _signaled = false;
  bool _localJoined = false;
  bool _audioControlBusy = false;
  Future<void> _statusWrite = Future<void>.value();
  final Set<int> _peers = {};

  void _update(VoiceCallPhase next, {String? message}) {
    phase = next;
    this.message = message;
    if (next != VoiceCallPhase.connected) {
      _remoteSilence?.cancel();
      _audioLevels.value = (local: 0, remote: 0);
    }
    notifyListeners();
  }

  void _reportVolume(List<AudioVolumeInfo> speakers, int uid) {
    var level = _audioLevels.value;
    double? remote;
    for (final speaker in speakers) {
      final id = speaker.uid;
      final volume = ((speaker.volume ?? 0) - 10).clamp(0, 170) / 170;
      if (id == 0 || id == uid) {
        level = (local: muted ? 0 : volume, remote: level.remote);
      } else if (_peers.contains(id)) {
        remote = max(remote ?? 0, volume);
      }
    }
    if (remote != null) {
      level = (local: level.local, remote: remote);
      _remoteSilence?.cancel();
      // Agora can stop emitting remote reports when audio goes quiet.
      _remoteSilence = Timer(const Duration(milliseconds: 400), () {
        _audioLevels.value = (local: _audioLevels.value.local, remote: 0);
      });
    }
    _audioLevels.value = level;
  }

  @override
  void dispose() {
    _remoteSilence?.cancel();
    _audioLevels.dispose();
    super.dispose();
  }
}

class VoiceCallController {
  VoiceCallController(
    this._api,
    Uri uri, {
    this.createEngine = createAgoraRtcEngine,
  }) {
    _signals = watchWorkspaceSocket(
      uri,
      decode: decodeVoiceCallSignal,
      onSenderChanged: (send) {
        _send = send;
        if (send != null && !_socketReady.isCompleted) {
          _socketReady.complete();
        } else if (send == null && _socketReady.isCompleted) {
          _socketReady = Completer<void>();
        }
        final disconnected = _disconnected;
        if (send != null &&
            disconnected != null &&
            _signal('call_reject', disconnected)) {
          _disconnected = null;
        }
      },
    ).listen((event) => unawaited(_receive(event)));
  }

  final WorkspaceApi _api;
  final RtcEngine Function() createEngine;
  final current = ValueNotifier<VoiceCall?>(null);
  late final StreamSubscription<VoiceCallSignal> _signals;
  void Function(WorkspaceRow)? _send;
  Completer<void> _socketReady = Completer<void>();
  VoiceCall? _disconnected;
  String? _viewer;
  bool _disposed = false;
  VoiceCallSignal? _verifyingInvite;
  Timer? _timeout;
  RtcEngine? _engine;
  Future<void>? _joinJob;
  Future<void>? _cleanup;
  static const _native = MethodChannel('dge.app/mobile');
  static const _endpoint = 'calls/calls';

  bool _isLive(VoiceCall call) =>
      !_disposed &&
      identical(current.value, call) &&
      call.phase != VoiceCallPhase.finished;

  Future<String?> _viewerId() async =>
      _viewer ??= _value(await _api.read('users/me'), 'id');

  bool _signal(String action, VoiceCall call) {
    final send = _send;
    if (send == null) return false;
    send({
      'action': action,
      'conversation_id': call.conversation,
      'channel_name': call.channel,
    });
    return true;
  }

  Future<void> _receive(VoiceCallSignal event) async {
    final active = current.value;
    if (_disposed) return;
    final invite = _verifyingInvite;
    if (event.action == 'call_reject' &&
        invite != null &&
        invite.channel == event.channel &&
        invite.conversation == event.conversation &&
        invite.user == event.user) {
      _verifyingInvite = null;
    }
    if (event.action == 'call_invite') {
      if (active != null || invite != null || event.user == _viewer) return;
      _verifyingInvite = event;
      try {
        final viewer = await _viewerId();
        if (viewer == null || viewer == event.user) return;
        final room = Uri.encodeComponent(event.conversation);
        final people = await _api.list(
          'conversations/get_conversation_participant/$room',
        );
        final ids = {
          for (final row in people)
            if (row['left_at'] == null) _value(row, 'user_id'),
        };
        if (_disposed ||
            _verifyingInvite != event ||
            current.value != null ||
            !ids.contains(viewer) ||
            !ids.contains(event.user)) {
          return;
        }
        final call = VoiceCall._(
          event.user,
          channel: event.channel,
          conversation: event.conversation,
          name: event.name ?? 'Incoming caller',
          incoming: true,
        );
        current.value = call;
        unawaited(HapticFeedback.mediumImpact());
        _schedule(call, const Duration(seconds: 45), 'Missed call');
      } on WorkspaceFailure {
        // A call can only be displayed after its participants are verified.
      } finally {
        if (_verifyingInvite == event) _verifyingInvite = null;
      }
      return;
    }
    if (active == null ||
        !_isLive(active) ||
        active.conversation != event.conversation ||
        active.channel != event.channel ||
        event.user == _viewer ||
        (active._peerId != null && active._peerId != event.user)) {
      return;
    }
    switch (event.action) {
      case 'call_reject':
        _finish(
          active,
          active.phase == VoiceCallPhase.ringing
              ? 'Call declined'
              : 'Call ended',
          signal: false,
        );
      case 'call_accept' when active.phase == VoiceCallPhase.ringing:
        active._peerId = event.user;
        _startMedia(active);
    }
  }

  void start(String conversation, String name) {
    if (_disposed || current.value != null) return;
    final random = Random.secure();
    final suffix = List.generate(
      8,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final call = VoiceCall._(
      null,
      conversation: conversation,
      channel: 'dge-$suffix',
      name: name,
      incoming: false,
    );
    current.value = call;
    unawaited(_invite(call));
  }

  Future<void> _invite(VoiceCall call) async {
    try {
      if (_send == null) {
        try {
          await _socketReady.future.timeout(const Duration(seconds: 10));
        } on TimeoutException {
          _finish(call, 'Call connection is offline. Try again shortly.');
          return;
        }
      }
      if (!_isLive(call)) return;
      if (!await _microphone()) {
        _finish(
          call,
          'Allow microphone access in your device settings to call.',
        );
        return;
      }
      if (!_isLive(call)) return;
      if (await _viewerId() == null) {
        _finish(call, 'Sign in again to make a call.');
        return;
      }
      if (!_isLive(call)) return;
      final row = await _api.write(
        '$_endpoint/create',
        data: {
          'conversation_id': call.conversation,
          'call_type': 'audio',
          'channel_name': call.channel,
        },
      );
      call._sessionId = _value(row, 'id');
      if (!_isLive(call)) {
        _writeStatus(call, 'missed');
        return;
      }
      if (call._sessionId == null || !_signal('call_invite', call)) {
        _finish(call, 'Could not start the call. Try again.');
        return;
      }
      call._signaled = true;
      call._update(VoiceCallPhase.ringing);
      _schedule(call, const Duration(seconds: 45), 'No answer');
    } on Exception {
      _finish(call, 'Could not start the call. Try again.');
    }
  }

  Future<void> accept(VoiceCall call) async {
    if (!_isLive(call) || call.phase != VoiceCallPhase.incoming) return;
    call._update(VoiceCallPhase.joining);
    try {
      if (!await _microphone()) {
        _finish(
          call,
          'Allow microphone access in your device settings to call.',
        );
        return;
      }
      if (_isLive(call)) _startMedia(call);
    } on Exception {
      _finish(call, 'Could not access the microphone.');
    }
  }

  Future<bool> _microphone() async =>
      await _native.invokeMethod<bool>('requestMicrophone') ?? false;

  void _startMedia(VoiceCall call) {
    call._update(VoiceCallPhase.joining);
    _schedule(call, const Duration(seconds: 25), 'Could not connect the call.');
    _joinJob = _join(call);
  }

  Future<void> _join(VoiceCall call) async {
    try {
      final uid = Random.secure().nextInt(0x7ffffffe) + 1;
      final credentials = await _token(call, uid);
      if (!_isLive(call)) return;
      final engine = createEngine();
      _engine = engine;
      await engine.initialize(RtcEngineContext(appId: credentials.appId));
      if (!_isLive(call)) return;
      engine.registerEventHandler(
        RtcEngineEventHandler(
          onJoinChannelSuccess: (_, _) {
            call._localJoined = true;
            _maybeConnected(call);
          },
          onUserJoined: (_, peer, _) {
            call._peers.add(peer);
            _maybeConnected(call);
          },
          onUserOffline: (_, peer, reason) {
            call._peers.remove(peer);
            if (!_isLive(call) ||
                call._peers.isNotEmpty ||
                call.connectedAt == null) {
              return;
            }
            if (reason == UserOfflineReasonType.userOfflineQuit) {
              _finish(call, 'Call ended', signal: false);
            } else {
              _reconnect(call);
            }
          },
          onConnectionStateChanged: (_, state, _) {
            if (!_isLive(call)) return;
            switch (state) {
              case ConnectionStateType.connectionStateConnected:
                _maybeConnected(call);
              case ConnectionStateType.connectionStateReconnecting:
                if (call.connectedAt != null) _reconnect(call);
              case ConnectionStateType.connectionStateFailed:
                _finish(call, 'The call connection was lost.');
              case ConnectionStateType.connectionStateDisconnected:
              case ConnectionStateType.connectionStateConnecting:
                break;
            }
          },
          onAudioVolumeIndication: (_, speakers, _, _) {
            if (_isLive(call) && call.phase == VoiceCallPhase.connected) {
              call._reportVolume(speakers, uid);
            }
          },
          onPermissionError: (_) =>
              _finish(call, 'Microphone permission is required.'),
          onTokenPrivilegeWillExpire: (_, _) =>
              unawaited(_renew(call, engine, uid)),
        ),
      );
      await engine.enableAudio();
      if (!_isLive(call)) return;
      try {
        await engine.enableAudioVolumeIndication(
          interval: 120,
          smooth: 4,
          reportVad: false,
        );
      } on Exception {
        // Volume meters are optional on devices without SDK support.
      }
      if (!_isLive(call)) return;
      await engine.setDefaultAudioRouteToSpeakerphone(false);
      if (!_isLive(call)) return;
      if (call.incoming && !_signal('call_accept', call)) {
        _finish(call, 'Call connection is offline. Try again.');
        return;
      }
      await engine.joinChannel(
        token: credentials.token,
        channelId: call.channel,
        uid: uid,
        options: const ChannelMediaOptions(
          channelProfile: ChannelProfileType.channelProfileCommunication,
          clientRoleType: ClientRoleType.clientRoleBroadcaster,
          publishMicrophoneTrack: true,
          autoSubscribeAudio: true,
          autoSubscribeVideo: false,
        ),
      );
    } on Exception {
      _finish(call, 'Could not connect the call. Try again.');
    }
  }

  Future<({String token, String appId})> _token(VoiceCall call, int uid) async {
    final row = await _api.write(
      '$_endpoint/agora/token',
      data: {'channel_name': call.channel, 'uid': uid, 'role': 1},
    );
    final token = _value(row, 'token');
    final appId = _value(row, 'app_id');
    if (token == null ||
        appId == null ||
        row?['uid'] != uid ||
        row?['channel_name'] != call.channel) {
      throw const WorkspaceFailure('Could not open the voice channel.');
    }
    return (token: token, appId: appId);
  }

  Future<void> _renew(VoiceCall call, RtcEngine engine, int uid) async {
    try {
      final credentials = await _token(call, uid);
      if (_isLive(call)) await engine.renewToken(credentials.token);
    } on Exception {
      if (_isLive(call)) {
        _finish(call, 'Could not renew the call connection.');
      }
    }
  }

  void _maybeConnected(VoiceCall call) {
    if (!_isLive(call) ||
        !call._localJoined ||
        call._peers.isEmpty ||
        call.phase == VoiceCallPhase.connected) {
      return;
    }
    _timeout?.cancel();
    if (call.connectedAt == null) {
      call.connectedAt = DateTime.now();
      _writeStatus(call, 'connected');
    }
    call._update(VoiceCallPhase.connected);
  }

  void _reconnect(VoiceCall call) {
    if (call.phase == VoiceCallPhase.reconnecting) return;
    call._update(VoiceCallPhase.reconnecting);
    _schedule(
      call,
      const Duration(seconds: 25),
      'The call connection was lost.',
    );
  }

  void _schedule(VoiceCall call, Duration duration, String message) {
    _timeout?.cancel();
    _timeout = Timer(duration, () => _finish(call, message));
  }

  Future<void> toggleAudio(VoiceCall call, {required bool speaker}) async {
    final engine = _engine;
    if (engine == null ||
        !_isLive(call) ||
        call.phase != VoiceCallPhase.connected ||
        call._audioControlBusy) {
      return;
    }
    call._audioControlBusy = true;
    try {
      if (speaker) {
        final enabled = !call.speaker;
        await engine.setEnableSpeakerphone(enabled);
        if (_isLive(call)) call.speaker = enabled;
      } else {
        final muted = !call.muted;
        await engine.muteLocalAudioStream(muted);
        if (_isLive(call)) {
          call.muted = muted;
          if (muted) {
            call._audioLevels.value = (
              local: 0,
              remote: call._audioLevels.value.remote,
            );
          }
        }
      }
      if (_isLive(call)) call._update(call.phase);
    } on Exception {
      if (_isLive(call)) {
        call._update(call.phase, message: 'Could not change audio settings.');
      }
    } finally {
      call._audioControlBusy = false;
    }
  }

  void end(VoiceCall call) => _finish(call, 'Call ended');

  void _finish(VoiceCall call, String message, {bool signal = true}) {
    if (!_isLive(call)) return;
    _timeout?.cancel();
    if (signal &&
        (call.incoming || call._signaled) &&
        !_signal('call_reject', call)) {
      _disconnected = call;
    }
    _writeStatus(call, call.connectedAt == null ? 'missed' : 'ended');
    _cleanup = _release();
    call._update(VoiceCallPhase.finished, message: message);
  }

  void _writeStatus(VoiceCall call, String status) {
    final id = call._sessionId;
    if (id == null) return;
    call._statusWrite = call._statusWrite.then((_) async {
      try {
        await _api.write(
          '$_endpoint/${Uri.encodeComponent(id)}/status/$status',
          method: 'PATCH',
        );
      } on WorkspaceFailure {
        // Releasing the device audio cannot depend on an audit request.
      }
    });
  }

  Future<void> dismiss(VoiceCall call) async {
    end(call);
    await _cleanup;
    if (!_disposed && identical(current.value, call)) {
      current.value = null;
      call.dispose();
    }
  }

  Future<void> _release() async {
    await _joinJob;
    _joinJob = null;
    final engine = _engine;
    _engine = null;
    if (engine == null) return;
    try {
      await engine.leaveChannel();
    } on Exception {
      // A partially initialized engine still needs to be released.
    }
    try {
      await engine.release();
    } on Exception {
      // The native engine may already have been released.
    }
  }

  void dispose() {
    final call = current.value;
    if (call != null) end(call);
    _disposed = true;
    if (!_socketReady.isCompleted) _socketReady.complete();
    unawaited(_signals.cancel());
    unawaited(_cleanup);
    current.dispose();
    call?.dispose();
  }
}
