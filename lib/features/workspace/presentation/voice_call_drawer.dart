import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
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
              const SizedBox(height: 8),
              _CallAvatar(call: call, phase: call.phase),
              const SizedBox(height: 2),
              Text(
                call.name,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 5),
              AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                child: Text(
                  status,
                  key: ValueKey(call.phase),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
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
                        key: const ValueKey('answer'),
                        label: 'Answer',
                        icon: Icons.call,
                        onPressed: () => unawaited(controller.accept(call)),
                        selected: true,
                      ),
                    if (connected)
                      _CallControl(
                        key: const ValueKey('mic'),
                        label: call.muted ? 'Unmute' : 'Mute',
                        icon: call.muted ? Icons.mic_off : Icons.mic_none,
                        onPressed: () => unawaited(
                          controller.toggleAudio(call, speaker: false),
                        ),
                        selected: call.muted,
                        toggle: true,
                      ),
                    _CallControl(
                      key: const ValueKey('hang-up'),
                      label: incoming ? 'Decline' : 'End call',
                      icon: Icons.call_end,
                      onPressed: () => controller.end(call),
                      destructive: true,
                    ),
                    if (connected)
                      _CallControl(
                        key: const ValueKey('speaker'),
                        label: 'Speaker',
                        icon: Icons.volume_up_outlined,
                        onPressed: () => unawaited(
                          controller.toggleAudio(call, speaker: true),
                        ),
                        selected: call.speaker,
                        toggle: true,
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

class _CallAvatar extends StatefulWidget {
  const _CallAvatar({required this.call, required this.phase});

  final VoiceCall call;
  final VoiceCallPhase phase;

  @override
  State<_CallAvatar> createState() => _CallAvatarState();
}

class _CallAvatarState extends State<_CallAvatar>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  void _updateMotion() {
    final waiting = switch (widget.phase) {
      VoiceCallPhase.connected || VoiceCallPhase.finished => false,
      _ => true,
    };
    if (waiting && !MediaQuery.disableAnimationsOf(context)) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse.reset();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateMotion();
  }

  @override
  void didUpdateWidget(covariant _CallAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) _updateMotion();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.call.name.trim();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: 142,
        child: ValueListenableBuilder(
          valueListenable: widget.call.audioLevels,
          child: CircleAvatar(
            radius: 40,
            backgroundColor: dgeGold,
            foregroundColor: Colors.white,
            child: Text(
              name.isEmpty ? '?' : name.characters.first.toUpperCase(),
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
          builder: (context, levels, avatar) => TweenAnimationBuilder<Offset>(
            tween: Tween(end: Offset(levels.local, levels.remote)),
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 135),
            child: avatar,
            builder: (context, level, avatar) => AnimatedBuilder(
              animation: _pulse,
              child: avatar,
              builder: (context, avatar) => CustomPaint(
                painter: _CallRipples(
                  pulse: _pulse.value,
                  level: level,
                  waiting: _pulse.isAnimating,
                  finished: widget.phase == VoiceCallPhase.finished,
                  reduceMotion: reduceMotion,
                ),
                child: Center(child: avatar),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CallRipples extends CustomPainter {
  const _CallRipples({
    required this.pulse,
    required this.level,
    required this.waiting,
    required this.finished,
    required this.reduceMotion,
  });

  final double pulse;
  final Offset level;
  final bool waiting;
  final bool finished;
  final bool reduceMotion;

  @override
  void paint(Canvas canvas, Size size) {
    if (finished) return;
    final center = size.center(Offset.zero);
    final paint = Paint()..style = PaintingStyle.stroke;
    for (var ring = 0; ring < 3; ring++) {
      final phase = (pulse + ring / 3) % 1;
      final strength = waiting
          ? 1 - phase
          : switch (ring) {
              0 => level.dx,
              1 => math.max(level.dx, level.dy),
              _ => level.dy,
            };
      final baseRadius = waiting ? 43 + phase * 24 : 44.0 + ring * 7;
      paint
        ..strokeWidth = 1.3 + strength * 1.5
        ..color = dgeGold.withValues(
          alpha: (ring == 0 ? .24 : .11) + strength * .34,
        );
      final path = Path();
      for (var step = 0; step <= 72; step++) {
        final angle = step * 2 * math.pi / 72;
        final ripple = reduceMotion
            ? 0.0
            : math.sin(angle * 3 - pulse * 2 * math.pi + ring * .9) *
                  (waiting ? 2 : strength * 6);
        final radius = baseRadius + ripple + (waiting ? 0 : strength * 3);
        final x = center.dx + math.cos(angle) * radius;
        final y = center.dy + math.sin(angle) * radius;
        if (step == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path..close(), paint);
    }
  }

  @override
  bool shouldRepaint(_CallRipples oldDelegate) =>
      pulse != oldDelegate.pulse ||
      level != oldDelegate.level ||
      waiting != oldDelegate.waiting ||
      finished != oldDelegate.finished ||
      reduceMotion != oldDelegate.reduceMotion;
}

class _CallControl extends StatefulWidget {
  const _CallControl({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.destructive = false,
    this.selected = false,
    this.toggle = false,
    super.key,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool destructive;
  final bool selected;
  final bool toggle;

  @override
  State<_CallControl> createState() => _CallControlState();
}

class _CallControlState extends State<_CallControl> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 170);
    final background = widget.destructive
        ? scheme.error
        : widget.selected
        ? dgeGold
        : scheme.surfaceContainerHighest;
    final foreground = widget.destructive
        ? scheme.onError
        : widget.selected
        ? Colors.white
        : scheme.onSurface;
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        Semantics(
          button: true,
          toggled: widget.toggle ? widget.selected : null,
          child: Tooltip(
            message: widget.label,
            child: AnimatedScale(
              scale: _pressed
                  ? .9
                  : widget.selected
                  ? 1.06
                  : 1,
              duration: duration,
              curve: Curves.easeOutCubic,
              child: SizedBox.square(
                dimension: 54,
                child: Material(
                  color: background,
                  animationDuration: duration,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onHighlightChanged: (pressed) {
                      if (mounted) setState(() => _pressed = pressed);
                    },
                    onTap: () {
                      unawaited(HapticFeedback.lightImpact());
                      widget.onPressed();
                    },
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: duration,
                        child: Icon(
                          widget.icon,
                          key: ValueKey((widget.icon, widget.selected)),
                          color: foreground,
                          size: 23,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Text(widget.label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}
