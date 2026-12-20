import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:dge_app/features/workspace/data/voice_call.dart';
import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _RtcEngine extends Mock implements RtcEngine;

Future<VoiceCall> _incoming(VoiceCallController controller) async {
  final received = Completer<VoiceCall>();
  void listener() {
    final call = controller.current.value;
    if (call != null && !received.isCompleted) received.complete(call);
  }

  controller.current.addListener(listener);
  try {
    return await received.future.timeout(const Duration(seconds: 3));
  } finally {
    controller.current.removeListener(listener);
  }
}

Future<void> _phase(VoiceCall call, VoiceCallPhase expected) async {
  if (call.phase == expected) return;
  final reached = Completer<void>();
  void listener() {
    if (call.phase == expected && !reached.isCompleted) reached.complete();
  }

  call.addListener(listener);
  try {
    await reached.future.timeout(const Duration(seconds: 3));
  } finally {
    call.removeListener(listener);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('connects and tears down outbound and inbound voice calls', () async {
    const mobile = MethodChannel('dge.app/mobile');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var allowMicrophone = true;
    messenger.setMockMethodCallHandler(mobile, (_) async => allowMicrophone);
    addTearDown(() => messenger.setMockMethodCallHandler(mobile, null));

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final connected = Completer<WebSocket>();
    server.listen((request) async {
      connected.complete(await WebSocketTransformer.upgrade(request));
    });
    final engine = _RtcEngine();
    late RtcEngineEventHandler events;
    registerFallbackValue(const RtcEngineContext());
    registerFallbackValue(const RtcEngineEventHandler());
    registerFallbackValue(const ChannelMediaOptions());
    when(() => engine.initialize(any())).thenAnswer((_) async {});
    when(() => engine.registerEventHandler(any())).thenAnswer((invocation) {
      events = invocation.positionalArguments.single as RtcEngineEventHandler;
    });
    when(engine.enableAudio).thenAnswer((_) async {});
    when(
      () => engine.enableAudioVolumeIndication(
        interval: 120,
        smooth: 4,
        reportVad: false,
      ),
    ).thenAnswer((_) async {});
    when(() => engine.setDefaultAudioRouteToSpeakerphone(false))
        .thenAnswer((_) async {});
    when(
      () => engine.joinChannel(
        token: any(named: 'token'),
        channelId: any(named: 'channelId'),
        uid: any(named: 'uid'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((_) async {});
    when(() => engine.muteLocalAudioStream(true)).thenAnswer((_) async {});
    when(() => engine.setEnableSpeakerphone(true)).thenAnswer((_) async {});
    when(engine.leaveChannel).thenAnswer((_) async {});
    when(engine.release).thenAnswer((_) async {});

    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/'));
    addTearDown(dio.close);
    final calls = <String>[];
    final ended = Completer<void>();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          calls.add(request.path);
          if (request.path == 'calls/calls/session/status/ended') {
            ended.complete();
          }
          final body = request.data is WorkspaceRow
              ? request.data as WorkspaceRow
              : null;
          final response = switch (request.path) {
            'users/me' => {'id': 'viewer'},
            'conversations/get_conversation_participant/thread' => [
              {'user_id': 'viewer'},
              {'user_id': 'peer'},
            ],
            'calls/calls/create' => {'id': 'session'},
            'calls/calls/agora/token' => {
              'token': 'rtc-token',
              'app_id': 'rtc-app',
              'channel_name': body!['channel_name'],
              'uid': body['uid'],
            },
            'calls/calls/session/status/connected' ||
            'calls/calls/session/status/ended' => <String, Object?>{},
            _ => throw StateError('Unexpected request ${request.path}'),
          };
          handler.resolve(Response(requestOptions: request, data: response));
        },
      ),
    );
    final controller = VoiceCallController(
      WorkspaceApi(dio, 'token'),
      Uri.parse('ws://127.0.0.1:${server.port}/chat/ws'),
      createEngine: () => engine,
    );
    addTearDown(controller.dispose);
    final peer = await connected.future.timeout(const Duration(seconds: 3));
    addTearDown(peer.close);
    final sent = StreamIterator<Object?>(peer);
    addTearDown(sent.cancel);
    Future<WorkspaceRow> nextSignal() async {
      expect(await sent.moveNext().timeout(const Duration(seconds: 3)), isTrue);
      return jsonDecode(sent.current! as String) as WorkspaceRow;
    }

    void signal(String action, String channel, {String sender = 'peer'}) {
      peer.add(
        jsonEncode({
          'action': action,
          'conversation_id': 'thread',
          'channel_name': channel,
          'user_id': sender,
          'caller_name': 'Lara',
        }),
      );
    }

    controller.start('thread', 'Lara');
    final outbound = controller.current.value!;
    expect(await nextSignal(), {
      'action': 'call_invite',
      'conversation_id': 'thread',
      'channel_name': outbound.channel,
    });
    expect(outbound.phase, VoiceCallPhase.ringing);
    signal('call_accept', outbound.channel, sender: 'viewer');
    signal('call_accept', outbound.channel);
    await _phase(outbound, VoiceCallPhase.joining);
    final options = await untilCalled(
      () => engine.joinChannel(
        token: 'rtc-token',
        channelId: outbound.channel,
        uid: any(named: 'uid'),
        options: any(named: 'options'),
      ),
    );
    expect(
      (options.namedArguments[#options]! as ChannelMediaOptions)
          .publishMicrophoneTrack,
      isTrue,
    );

    const rtc = RtcConnection();
    events.onJoinChannelSuccess!(rtc, 0);
    expect(outbound.phase, VoiceCallPhase.joining);
    events.onUserJoined!(rtc, 22, 0);
    expect(outbound.phase, VoiceCallPhase.connected);
    events.onAudioVolumeIndication!(
      rtc,
      const [AudioVolumeInfo(uid: 0, volume: 95)],
      1,
      95,
    );
    expect(outbound.audioLevels.value, (local: .5, remote: 0.0));
    events.onAudioVolumeIndication!(
      rtc,
      const [
        AudioVolumeInfo(uid: 22, volume: 180),
        AudioVolumeInfo(uid: 23, volume: 255),
      ],
      2,
      255,
    );
    expect(outbound.audioLevels.value, (local: .5, remote: 1.0));
    await controller.toggleAudio(outbound, speaker: false);
    await controller.toggleAudio(outbound, speaker: true);
    expect(outbound.muted, isTrue);
    expect(outbound.speaker, isTrue);
    events.onAudioVolumeIndication!(
      rtc,
      const [AudioVolumeInfo(uid: 0, volume: 200)],
      1,
      200,
    );
    expect(outbound.audioLevels.value, (local: 0.0, remote: 1.0));
    controller.end(outbound);
    expect(outbound.audioLevels.value, (local: 0.0, remote: 0.0));
    expect((await nextSignal())['action'], 'call_reject');
    await controller.dismiss(outbound);
    verify(engine.release).called(1);
    await ended.future.timeout(const Duration(seconds: 3));
    expect(
      calls,
      containsAllInOrder([
        'calls/calls/create',
        'calls/calls/agora/token',
        'calls/calls/session/status/connected',
        'calls/calls/session/status/ended',
      ]),
    );

    final incoming = _incoming(controller);
    signal('call_invite', 'thread-owner-call');
    final inbound = await incoming;
    expect(inbound.name, 'Lara');
    expect(inbound.phase, VoiceCallPhase.incoming);
    await controller.accept(inbound);
    expect((await nextSignal())['action'], 'call_accept');
    signal('call_reject', inbound.channel);
    await _phase(inbound, VoiceCallPhase.finished);
    await controller.dismiss(inbound);

    allowMicrophone = false;
    controller.start('thread', 'Lara');
    final denied = controller.current.value!;
    await _phase(denied, VoiceCallPhase.finished);
    expect(denied.message, contains('Allow microphone access'));
    await controller.dismiss(denied);
  });
}
