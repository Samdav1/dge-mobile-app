import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/button_loading_label.dart';
import '../../../../core/widgets/dge_app_bar.dart';
import '../../domain/entities/auth_failure.dart';

enum SignInRecovery { retry, reset }

class SignInFailureDrawer extends StatelessWidget {
  const SignInFailureDrawer(this.issue, {super.key});

  final SignInIssue issue;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return _FeedbackBody(
      badge: CircleAvatar(
        radius: 28,
        backgroundColor: colors.errorContainer,
        child: Icon(
          Icons.gpp_bad_outlined,
          size: 30,
          color: colors.onErrorContainer,
        ),
      ),
      title: 'Unable to Sign In',
      children: [
        Card(
          color: colors.errorContainer,
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: Icon(Icons.error_outline, color: colors.onErrorContainer),
            title: Text(
              issue.title,
              style: TextStyle(color: colors.onErrorContainer),
            ),
            subtitle: Text(
              issue.message,
              style: TextStyle(color: colors.onErrorContainer),
            ),
          ),
        ),
        const SizedBox(height: 16),
        _GoldAction(
          icon: Icons.refresh,
          label: 'Try Again',
          onPressed: () => Navigator.pop(context, SignInRecovery.retry),
        ),
        if (issue == SignInIssue.credentials) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(context, SignInRecovery.reset),
            icon: const Icon(Icons.lock_reset_outlined),
            label: const Text('Reset Password'),
          ),
        ],
      ],
    );
  }
}

class SignInSuccessDrawer extends StatefulWidget {
  const SignInSuccessDrawer({
    required this.identifier,
    required this.switchAccount,
    super.key,
  });

  final String identifier;
  final Future<bool> Function() switchAccount;

  @override
  State<SignInSuccessDrawer> createState() => _SignInSuccessDrawerState();
}

class _SignInSuccessDrawerState extends State<SignInSuccessDrawer> {
  static const _delay = Duration(seconds: 5);
  static const _actionGold = Color(0xFFB88A1E);
  Timer? _timer;
  bool _switching = false;
  bool _switchFailed = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(_delay, _enter);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _enter() {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _timer?.cancel();
    Navigator.pop(context);
  }

  Future<void> _switch() async {
    _timer?.cancel();
    setState(() {
      _switching = true;
      _switchFailed = false;
    });
    final signedOut = await widget.switchAccount();
    if (!mounted) return;
    if (signedOut) {
      _enter();
    } else {
      setState(() {
        _switching = false;
        _switchFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final muted = dark
        ? theme.colorScheme.onSurfaceVariant
        : const Color(0xFF6B7280);
    return PopScope(
      canPop: false,
      child: _FeedbackBody(
        badge: CircleAvatar(
          radius: 28,
          backgroundColor: dark
              ? const Color(0xFF164C33)
              : const Color(0xFFECFDF5),
          child: const CircleAvatar(
            radius: 16,
            backgroundColor: Color(0xFF059669),
            child: Icon(Icons.check_rounded, color: Colors.white, size: 21),
          ),
        ),
        title: 'Login Successful!',
        subtitle: Text(
          'Welcome back!',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(color: muted),
        ),
        children: [
          _SignedInAccount(identifier: widget.identifier, muted: muted),
          const SizedBox(height: 18),
          if (!_switching && !_switchFailed) ...[
            Text(
              'Redirecting to Ecosystem…',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: muted,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 8),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: _delay,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                color: _actionGold,
                backgroundColor: dark
                    ? theme.colorScheme.surfaceContainerHighest
                    : const Color(0xFFF1EFEA),
                trackGap: 0,
                stopIndicatorRadius: 0,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (_switchFailed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Could not switch accounts. Please try again.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _actionGold,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _switching ? null : _enter,
            iconAlignment: IconAlignment.end,
            icon: const Icon(Icons.arrow_forward_rounded, size: 18),
            label: const Text('Enter DGE SPACE'),
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.center,
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: muted,
                textStyle: theme.textTheme.labelLarge?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              onPressed: _switching ? null : _switch,
              child: ButtonLoadingLabel(
                loading: _switching,
                filled: false,
                spinnerColor: muted,
                label: 'Switch Account',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SignedInAccount extends StatelessWidget {
  const _SignedInAccount({required this.identifier, required this.muted});

  final String identifier;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final initial = identifier.trim().characters.firstOrNull;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark
            ? theme.colorScheme.surfaceContainer
            : const Color(0xFFF8F7F4),
        border: Border.all(
          color: dark
              ? theme.colorScheme.outlineVariant
              : const Color(0xFFECE8E1),
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          spacing: 12,
          children: [
            ExcludeSemantics(
              child: CircleAvatar(
                radius: 20,
                backgroundColor: dark
                    ? const Color(0xFF493814)
                    : const Color(0xFFFDF6E3),
                foregroundColor: dark
                    ? const Color(0xFFF5D991)
                    : const Color(0xFF92660A),
                child: Text(
                  initial?.toUpperCase() ?? '?',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Text(
                    'SIGNED IN AS',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: muted,
                      fontSize: 11,
                    ),
                  ),
                  Text(
                    identifier,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: dark
                          ? theme.colorScheme.onSurface
                          : const Color(0xFF18181B),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedbackBody extends StatelessWidget {
  const _FeedbackBody({
    required this.badge,
    required this.title,
    required this.children,
    this.subtitle,
  });

  final Widget badge;
  final String title;
  final Widget? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: badge),
            const SizedBox(height: 12),
            Text(
              title,
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            ?subtitle,
            const SizedBox(height: 18),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _GoldAction extends StatelessWidget {
  const _GoldAction({required this.label, required this.icon, this.onPressed});

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    style: FilledButton.styleFrom(
      backgroundColor: dgeGold,
      foregroundColor: Colors.white,
      minimumSize: const Size.fromHeight(44),
    ),
    onPressed: onPressed,
    icon: Icon(icon),
    label: Text(label),
  );
}
