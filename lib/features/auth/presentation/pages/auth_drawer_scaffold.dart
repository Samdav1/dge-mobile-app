import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/dge_app_bar.dart';

Color authDrawerBackground(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? Colors.black
    : Colors.white;

class AuthDrawerScaffold extends StatelessWidget {
  const AuthDrawerScaffold({
    required this.drawer,
    this.compactHero = false,
    this.showBack = false,
    this.onBack,
    super.key,
  });

  final Widget Function(BuildContext context, double minHeight) drawer;
  final bool compactHero;
  final bool showBack;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final background = authDrawerBackground(context);
    final compact = MediaQuery.sizeOf(context).width < 600;
    return Scaffold(
      backgroundColor: background,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final heroFraction = compactHero ? .17 : (compact ? .29 : .22);
            final heroHeight = (constraints.maxHeight * heroFraction).clamp(
              96.0,
              compactHero ? 160.0 : 270.0,
            );
            final drawerHeight = (constraints.maxHeight - heroHeight).clamp(
              0.0,
              double.infinity,
            );
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Stack(
                    fit: StackFit.passthrough,
                    children: [
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: heroHeight + _AuthHero.drawerOverlap,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            const _AuthHero(),
                            if (showBack || onBack != null)
                              PositionedDirectional(
                                top: 8,
                                start: 8,
                                child: IconButton.filled(
                                  tooltip: 'Back',
                                  style: IconButton.styleFrom(
                                    backgroundColor: dgeGold,
                                    foregroundColor: const Color(0xFF19160E),
                                  ),
                                  onPressed: onBack,
                                  icon: const Icon(Icons.arrow_back),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.only(top: heroHeight),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: background,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(32),
                            ),
                          ),
                          child: drawer(context, drawerHeight),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _AuthHero extends StatefulWidget {
  const _AuthHero();

  static const drawerOverlap = 22.0;

  @override
  State<_AuthHero> createState() => _AuthHeroState();
}

class _AuthHeroState extends State<_AuthHero> {
  static const _slides = [
    ('dge_community', 'Join thousands of professionals growing their business'),
    ('dge_hero_bg', 'Work from anywhere with our secure platform'),
    ('dge_job_listing', 'Connect with clients and find your next job'),
  ];
  final _pages = PageController();
  int _current = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      PageView.builder(
        controller: _pages,
        itemCount: _slides.length,
        onPageChanged: (index) => setState(() => _current = index),
        itemBuilder: (context, index) {
          final (image, caption) = _slides[index];
          return Stack(
            fit: StackFit.expand,
            children: [
              Image.asset('assets/auth/$image.jpg', fit: BoxFit.cover),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x22000000), Color(0xB9000000)],
                  ),
                ),
              ),
              Positioned(
                left: 24,
                right: 24,
                bottom: 20 + _AuthHero.drawerOverlap,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xD921211F),
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 9,
                    ),
                    child: Text(
                      caption,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
      Positioned(
        left: 24,
        bottom: _AuthHero.drawerOverlap,
        child: Row(
          children: [
            for (var index = 0; index < _slides.length; index++)
              Semantics(
                selected: index == _current,
                child: InkWell(
                  onTap: () => _pages.animateToPage(
                    index,
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOut,
                  ),
                  child: Tooltip(
                    message: 'Slide ${index + 1} of ${_slides.length}',
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 6,
                        horizontal: 3,
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: index == _current ? 19 : 7,
                        height: 4,
                        decoration: BoxDecoration(
                          color: index == _current
                              ? dgeGold
                              : const Color(0x99FFFFFF),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  );
}
