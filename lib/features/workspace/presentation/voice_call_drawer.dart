import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_app_bar.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/ride_socket.dart';
import '../data/voice_call.dart';
import '../data/workspace_api.dart';
import 'workspace_ui.dart';

final voiceCallProvider = Provider<VoiceCallController?>((ref) {
  if (!mobileVoiceCalls) return null;
  final token = ref.watch(
    authControllerProvider.select((state) => state.session?.accessToken),
  );
  if (token == null) return null;
  try {
    final api = ref.watch(workspaceApiProvider);
    final uri = rideSocketUri(
      api.apiBaseUrl,
      token,
      websocketBase: const String.fromEnvironment('DGE_WS_BASE_URL'),
    );
    if (uri == null) return null;
    final controller = VoiceCallController(api, uri);
    ref.onDispose(controller.dispose);
    return controller;
  } on WorkspaceFailure {
    return null;
  }
});

class VoiceCallHost extends ConsumerStatefulWidget {
  const VoiceCallHost({
    required this.navigatorKey,
    required this.child,
    super.key,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  ConsumerState<VoiceCallHost> createState() => _VoiceCallHostState();
}

class _VoiceCallHostState extends ConsumerState<VoiceCallHost> {
  VoiceCallController? _controller;
  ModalRoute<void>? _route;
  bool _showing = false;

  void _changeController(VoiceCallController? controller) {
    _controller?.current.removeListener(_open);
    _controller = controller;
    if (_route case final route?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    controller?.current.addListener(_open);
    _open();
  }

  void _open() {
    final controller = _controller;
    final call = controller?.current.value;
    if (call == null || _showing) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigator = widget.navigatorKey.currentState;
      final overlay = navigator?.overlay;
      if (!mounted ||
          !identical(_controller, controller) ||
          !identical(controller!.current.value, call) ||
          overlay == null ||
          _showing) {
        return;
      }
      unawaited(_show(overlay.context, controller, call));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _show(
    BuildContext context,
    VoiceCallController controller,
    VoiceCall call,
  ) async {
    _showing = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        useSafeArea: true,
        isDismissible: false,
        enableDrag: false,
        showDragHandle: false,
        barrierColor: Colors.black54,
        builder: (context) {
          _route = ModalRoute.of<void>(context);
          return _VoiceCallDrawer(controller: controller, call: call);
        },
      );
      if (identical(_controller, controller)) await controller.dismiss(call);
    } finally {
      _route = null;
      _showing = false;
      if (mounted) _open();
    }
  }

  @override
  void dispose() {
    _controller?.current.removeListener(_open);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(voiceCallProvider);
    if (!identical(controller, _controller)) _changeController(controller);
    return widget.child;
  }
}

class _VoiceCallDrawer extends StatefulWidget {
  const _VoiceCallDrawer({required this.controller, required this.call});

  final VoiceCallController controller;
  final VoiceCall call;

  @override
  State<_VoiceCallDrawer> createState() => _VoiceCallDrawerState();
}

class _VoiceCallDrawerState extends State<_VoiceCallDrawer> {
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    widget.call.addListener(_update);
    _update();
  }

  void _update() {
    final connected = widget.call.phase == VoiceCallPhase.connected;
    if (connected) {
      _clock ??= Timer.periodic(const Duration(seconds: 1), (_) {
        setState(() {});
      });
    } else {
      _clock?.cancel();
      _clock = null;
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.call.removeListener(_update);
    _clock?.cancel();
    super.dispose();
  }

  String _time(DateTime start) {
    final seconds = DateTime.now().difference(start).inSeconds.clamp(0, 86400);
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
        '${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final call = widget.call;
    final controller = widget.controller;
    final theme = Theme.of(context);
    final connected = call.phase == VoiceCallPhase.connected;
    final incoming = call.phase == VoiceCallPhase.incoming;
    final finished = call.phase == VoiceCallPhase.finished;
    final status = switch (call.phase) {
      VoiceCallPhase.preparing => 'Starting call…',
      VoiceCallPhase.ringing => 'Ringing…',
      VoiceCallPhase.incoming => 'Incoming voice call',
      VoiceCallPhase.joining => 'Connecting…',
      VoiceCallPhase.connected => _time(call.connectedAt!),
      VoiceCallPhase.reconnecting => 'Reconnecting…',
      VoiceCallPhase.finished => call.message ?? 'Call ended',
    };
    return PopScope(
      canPop: finished,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: dgeGold,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 18),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  'DGE Space Voice',
                  style: theme.textTheme.labelLarge,
                ),
              ),
              const SizedBox(height: 20),
              CircleAvatar(
                radius: 40,
                backgroundColor: dgeGold,
                foregroundColor: Colors.white,
                child: Text(
                  call.name.trim().isEmpty
                      ? '?'
                      : call.name.trim().characters.first.toUpperCase(),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                call.name,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 5),
              Text(
                status,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              if (connected && call.message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(call.message!, textAlign: TextAlign.center),
                ),
              const SizedBox(height: 24),
              if (finished)
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                )
              else
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 18,
                  runSpacing: 12,
                  children: [
                    if (incoming)
                      _CallControl(
                        label: 'Answer',
                        icon: Icons.call,
                        onPressed: () => unawaited(controller.accept(call)),
                        selected: true,
                      ),
                    if (connected)
                      _CallControl(
                        label: call.muted ? 'Unmute' : 'Mute',
                        icon: call.muted ? Icons.mic_off : Icons.mic_none,
                        onPressed: () => unawaited(
                          controller.toggleAudio(call, speaker: false),
                        ),
                        selected: call.muted,
                      ),
                    _CallControl(
                      label: incoming ? 'Decline' : 'End call',
                      icon: Icons.call_end,
                      onPressed: () => controller.end(call),
                      destructive: true,
                    ),
                    if (connected)
                      _CallControl(
                        label: 'Speaker',
                        icon: Icons.volume_up_outlined,
                        onPressed: () => unawaited(
                          controller.toggleAudio(call, speaker: true),
                        ),
                        selected: call.speaker,
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CallControl extends StatelessWidget {
  const _CallControl({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.destructive = false,
    this.selected = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool destructive;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        IconButton.filled(
          onPressed: onPressed,
          tooltip: label,
          isSelected: selected,
          style: IconButton.styleFrom(
            backgroundColor: destructive
                ? scheme.error
                : selected
                ? dgeGold
                : scheme.surfaceContainerHighest,
            foregroundColor: destructive
                ? scheme.onError
                : selected
                ? Colors.white
                : scheme.onSurface,
            minimumSize: const Size.square(50),
          ),
          icon: Icon(icon),
        ),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}
