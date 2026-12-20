import 'package:material_ui/material_ui.dart';

import '../domain/ecosystem_repository.dart';

class EcosystemErrorCard extends StatefulWidget {
  const EcosystemErrorCard({
    required this.failure,
    required this.fallbackTitle,
    super.key,
  });

  final EcosystemFailure failure;
  final String fallbackTitle;

  @override
  State<EcosystemErrorCard> createState() => _EcosystemErrorCardState();
}

class _EcosystemErrorCardState extends State<EcosystemErrorCard> {
  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(covariant EcosystemErrorCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.failure != widget.failure) _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
      Scrollable.ensureVisible(
        context,
        alignment: .5,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final failure = widget.failure;
    final title = switch (failure.kind) {
      EcosystemFailureKind.connection => 'Connection interrupted',
      EcosystemFailureKind.timeout => 'Request timed out',
      EcosystemFailureKind.unconfirmed => 'Submission could not be confirmed',
      EcosystemFailureKind.signIn => 'Sign-in required',
      EcosystemFailureKind.access => 'Action unavailable',
      EcosystemFailureKind.validation => 'Check your details',
      EcosystemFailureKind.conflict => 'Request already exists or has changed',
      EcosystemFailureKind.wallet => 'Insufficient wallet balance',
      EcosystemFailureKind.rateLimit => 'Too many attempts',
      EcosystemFailureKind.unavailable => 'Service temporarily unavailable',
      EcosystemFailureKind.request => widget.fallbackTitle,
    };
    return Semantics(
      liveRegion: true,
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            colors.errorContainer.withValues(alpha: .34),
            colors.surface,
          ),
          border: Border.all(color: colors.error.withValues(alpha: .32)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Icon(Icons.error_outline, color: colors.error, size: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(title, style: theme.textTheme.titleSmall),
                    Text(failure.message, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
