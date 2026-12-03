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
      icon: Icons.gpp_bad_outlined,
      iconColor: colors.onErrorContainer,
      iconBackground: colors.errorContainer,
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
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return PopScope(
      canPop: false,
      child: _FeedbackBody(
        icon: Icons.check_circle,
        iconColor: dark ? const Color(0xFF88DDA9) : const Color(0xFF137139),
        iconBackground: dark
            ? const Color(0xFF164C33)
            : const Color(0xFFE9F8EF),
        title: 'Login Successful!',
        subtitle: 'Welcome back!',
        children: [
          Card(
            color: dark ? const Color(0xFF121212) : colors.surfaceContainerLow,
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person_outline)),
              title: const Text('Signed in as'),
              subtitle: Text(widget.identifier),
            ),
          ),
          const SizedBox(height: 18),
          if (!_switching && !_switchFailed) ...[
            const Text('Redirecting to Ecosystem…'),
            const SizedBox(height: 6),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: _delay,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                color: dgeGold,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (_switchFailed)
            const Text('Could not switch accounts. Please try again.'),
          _GoldAction(
            icon: Icons.arrow_forward,
            label: 'Enter DGE SPACE',
            onPressed: _switching ? null : _enter,
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _switching ? null : _switch,
            child: ButtonLoadingLabel(
              loading: _switching,
              filled: false,
              icon: Icons.switch_account_outlined,
              label: 'Switch Account',
            ),
          ),
        ],
      ),
    );
  }
}

class _FeedbackBody extends StatelessWidget {
  const _FeedbackBody({
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
    required this.title,
    required this.children,
    this.subtitle,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBackground;
  final String title;
  final String? subtitle;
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
            Center(
              child: CircleAvatar(
                radius: 28,
                backgroundColor: iconBackground,
                child: Icon(icon, size: 30, color: iconColor),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            if (subtitle case final text?)
              Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(color: iconColor),
              ),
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
