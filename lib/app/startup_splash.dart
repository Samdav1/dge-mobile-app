import 'package:material_ui/material_ui.dart';

import '../core/widgets/dge_app_bar.dart';

class StartupSplash extends StatefulWidget {
  const StartupSplash({required this.child, super.key});

  final Widget child;

  @override
  State<StartupSplash> createState() => _StartupSplashState();
}

class _StartupSplashState extends State<StartupSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _transition =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 850),
        animationBehavior: AnimationBehavior.preserve,
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) setState(() {});
      });
  late final Animation<double> _opacity = _transition.drive(
    Tween<double>(
      begin: 1,
      end: 0,
    ).chain(CurveTween(curve: const Interval(.7, 1, curve: Curves.easeOut))),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _transition.value = 1;
    } else if (_transition.isDismissed) {
      _transition.forward();
    }
  }

  @override
  void dispose() {
    _transition.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showing = !_transition.isCompleted;
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          ignoring: showing,
          child: ExcludeSemantics(excluding: showing, child: widget.child),
        ),
        if (showing)
          FadeTransition(
            opacity: _opacity,
            child: ColoredBox(
              color: dgeGold,
              child: Center(
                child: Image.asset(
                  'assets/auth/dge-logo.png',
                  key: const ValueKey('startup-dge-logo'),
                  width: 156,
                  color: Colors.white,
                  colorBlendMode: BlendMode.srcIn,
                  semanticLabel: 'Starting DGE',
                ),
              ),
            ),
          ),
      ],
    );
  }
}
