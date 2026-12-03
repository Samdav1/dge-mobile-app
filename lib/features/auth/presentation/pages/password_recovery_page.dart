import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/button_loading_label.dart';
import '../../../../core/widgets/dge_app_bar.dart';
import '../../domain/entities/auth_failure.dart';
import '../auth_controller.dart';
import '../password_rules.dart';
import 'auth_drawer_scaffold.dart';

class PasswordRecoveryPage extends ConsumerStatefulWidget {
  const PasswordRecoveryPage({super.key, this.initialEmail = '', this.token});

  final String initialEmail;
  final String? token;

  @override
  ConsumerState<PasswordRecoveryPage> createState() =>
      _PasswordRecoveryPageState();
}

enum _Step { email, sent, password, complete }

class _PasswordRecoveryPageState extends ConsumerState<PasswordRecoveryPage> {
  static const _emailChannel = MethodChannel('dge.app/email');
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  late final _email = TextEditingController(
    text: _emailPattern.hasMatch(widget.initialEmail.trim())
        ? widget.initialEmail.trim()
        : '',
  );
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  late _Step _step = widget.token == null ? _Step.email : _Step.password;
  bool _busy = false;
  bool _showPassword = false;
  bool _showConfirmation = false;
  String? _feedback;
  DateTime? _sentAt;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _sendLink() async {
    final address = _email.text.trim();
    if (!_emailPattern.hasMatch(address)) {
      setState(() => _feedback = 'Enter a valid email address.');
      return;
    }
    final sentAt = _sentAt;
    if (_step == _Step.sent &&
        sentAt != null &&
        DateTime.now().difference(sentAt) < const Duration(seconds: 30)) {
      setState(
        () => _feedback = 'Wait 30 seconds before requesting another link.',
      );
      return;
    }
    final resend = _step == _Step.sent;
    await _submit(() async {
      await ref.read(authRepositoryProvider).requestPasswordReset(address);
      if (!mounted) return;
      setState(() {
        _step = _Step.sent;
        _sentAt = DateTime.now();
        if (resend) _feedback = 'If an account exists, another link was sent.';
      });
    });
  }

  Future<void> _changePassword() async {
    final password = _password.text;
    final token = widget.token;
    if (token == null || token.isEmpty) {
      setState(() => _feedback = 'Request a new password reset link.');
      return;
    }
    if (!passwordRules.every((rule) => rule.$2(password)) ||
        password != _confirmation.text) {
      setState(
        () => _feedback =
            'Meet every password requirement and confirm your password.',
      );
      return;
    }
    await _submit(() async {
      await ref
          .read(authRepositoryProvider)
          .changePassword(password: password, token: token);
      if (!mounted) return;
      _password.clear();
      _confirmation.clear();
      setState(() => _step = _Step.complete);
    });
  }

  Future<void> _submit(Future<void> Function() action) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      await action();
    } on AuthFailure catch (failure) {
      if (mounted) setState(() => _feedback = failure.message);
    } on Exception {
      if (mounted) {
        setState(
          () => _feedback = 'Could not complete the request. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openEmail() async {
    try {
      if (await _emailChannel.invokeMethod<bool>('openInbox') ?? false) return;
    } on PlatformException {
      // Some devices have no email app.
    } on MissingPluginException {
      // Opening the inbox is available on supported mobile devices.
    }
    if (mounted) {
      setState(
        () => _feedback = 'Open your email app or webmail to find the link.',
      );
    }
  }

  void _backToLogin() =>
      Navigator.of(context).popUntil((route) => route.isFirst);

  void _showEmail() {
    setState(() {
      _step = _Step.email;
      _feedback = null;
      _password.clear();
      _confirmation.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final surface = dark ? const Color(0xFF121212) : const Color(0xFFF8F7F4);
    final ink = dark ? Colors.white : Colors.black;
    final muted = dark ? const Color(0xFFD0D0D0) : const Color(0xFF646464);
    return AuthDrawerScaffold(
      compactHero: true,
      showBack: true,
      onBack: _busy ? null : _goBack,
      drawer: (context, minHeight) => Container(
        constraints: BoxConstraints(minHeight: minHeight),
        padding: EdgeInsets.fromLTRB(
          24,
          24,
          24,
          12 + MediaQuery.viewPaddingOf(context).bottom,
        ),
        child: IntrinsicHeight(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Image.asset(
                  'assets/auth/dge-logo.png',
                  height: 28,
                  semanticLabel: 'DGE',
                ),
              ),
              const SizedBox(height: 12),
              if (_step == _Step.sent) const Spacer(),
              _heading(ink, muted),
              if (_step == _Step.email) _emailForm(surface, ink, muted),
              if (_step == _Step.password) _passwordForm(surface, ink, muted),
              if (_step == _Step.sent) _sentDetails(surface, ink),
              if (_feedback case final feedback?)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      feedback,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: ink),
                    ),
                  ),
                ),
              if (_step == _Step.sent) ...[
                const Spacer(),
                _action('Open Email App', _openEmail),
              ],
              const SizedBox(height: 10),
              Center(
                child: TextButton(
                  onPressed: _busy ? null : _backToLogin,
                  style: TextButton.styleFrom(foregroundColor: dgeGold),
                  child: const Text('Back to Login'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _goBack() {
    if (_step == _Step.sent) {
      _showEmail();
    } else {
      _backToLogin();
    }
  }

  Widget _heading(Color ink, Color muted) {
    final (title, description, icon) = switch (_step) {
      _Step.email => (
        'Forgot Password',
        'Enter your DGE SPACE account email to receive recovery instructions.',
        Icons.lock_reset,
      ),
      _Step.sent => (
        'Check your email',
        'If an account exists, we sent a password reset link to',
        Icons.send,
      ),
      _Step.password => (
        'Reset Password',
        'Create a new, strong password to secure your account.',
        Icons.key,
      ),
      _Step.complete => (
        'Password reset',
        'You can now sign in with your new password.',
        Icons.check,
      ),
    };
    return Column(
      children: [
        CircleAvatar(
          radius: 31,
          backgroundColor: dgeGold.withValues(alpha: .2),
          child: Icon(icon, color: dgeGold, size: 30),
        ),
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: ink,
            fontSize: 26,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          description,
          textAlign: TextAlign.center,
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _emailForm(Color surface, Color ink, Color muted) => DecoratedBox(
    decoration: BoxDecoration(
      color: surface,
      borderRadius: BorderRadius.circular(16),
      boxShadow: const [
        BoxShadow(
          color: Color(0x14000000),
          blurRadius: 12,
          offset: Offset(0, 6),
        ),
      ],
    ),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _email,
            enabled: !_busy,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _sendLink(),
            style: TextStyle(color: ink),
            decoration: InputDecoration(
              labelText: 'Email address',
              labelStyle: TextStyle(color: muted),
              prefixIcon: const Icon(Icons.alternate_email, color: dgeGold),
              filled: true,
              fillColor: surface,
              enabledBorder: _fieldBorder(),
              focusedBorder: _fieldBorder(width: 1.5),
            ),
          ),
          const SizedBox(height: 14),
          _action('Send Reset Link', _sendLink),
        ],
      ),
    ),
  );

  Widget _sentDetails(Color surface, Color ink) => Column(
    children: [
      ActionChip(
        avatar: Icon(Icons.edit_outlined, size: 16, color: ink),
        backgroundColor: surface,
        onPressed: _busy ? null : _showEmail,
        label: Text(_email.text.trim(), style: TextStyle(color: ink)),
      ),
      const SizedBox(height: 16),
      TextButton(
        onPressed: _busy ? null : _sendLink,
        child: const Text(
          'Didn’t get the email? Resend',
          style: TextStyle(color: dgeGold),
        ),
      ),
    ],
  );

  Widget _passwordForm(Color surface, Color ink, Color muted) {
    final checks = passwordRules
        .map((rule) => rule.$2(_password.text))
        .toList();
    final passed = checks.where((check) => check).length;
    final matches =
        _confirmation.text.isNotEmpty && _confirmation.text == _password.text;
    final green = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF80DBA0)
        : const Color(0xFF177D47);
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _passwordField(
            _password,
            'New password',
            _showPassword,
            () {
              setState(() => _showPassword = !_showPassword);
            },
            ink,
            muted,
          ),
          const SizedBox(height: 12),
          DecoratedBox(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Password strength · ${passed * 20}%',
                    style: TextStyle(color: ink, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 7),
                  LinearProgressIndicator(
                    value: passed / checks.length,
                    color: passed == checks.length ? green : dgeGold,
                  ),
                  const SizedBox(height: 10),
                  for (var i = 0; i < checks.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Icon(
                            checks[i]
                                ? Icons.check_circle
                                : Icons.radio_button_unchecked,
                            size: 16,
                            color: checks[i] ? green : muted,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              passwordRules[i].$1,
                              style: TextStyle(color: ink),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _passwordField(
            _confirmation,
            'Confirm new password',
            _showConfirmation,
            () {
              setState(() => _showConfirmation = !_showConfirmation);
            },
            ink,
            muted,
          ),
          if (_confirmation.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                matches ? 'Passwords match' : 'Passwords do not match',
                style: TextStyle(color: matches ? green : muted),
              ),
            ),
          const SizedBox(height: 14),
          _action('Reset Password', _changePassword),
          Center(
            child: TextButton(
              onPressed: _busy ? null : _showEmail,
              style: TextButton.styleFrom(foregroundColor: dgeGold),
              child: const Text('Request a new link'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _passwordField(
    TextEditingController controller,
    String label,
    bool visible,
    VoidCallback toggle,
    Color ink,
    Color muted,
  ) => TextField(
    controller: controller,
    enabled: !_busy,
    obscureText: !visible,
    style: TextStyle(color: ink),
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: const [AutofillHints.newPassword],
    onChanged: (_) => setState(() {}),
    decoration: InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: muted),
      prefixIcon: const Icon(Icons.lock_outline),
      suffixIcon: IconButton(
        tooltip: visible ? 'Hide password' : 'Show password',
        onPressed: toggle,
        icon: Icon(
          visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        ),
      ),
      filled: true,
      fillColor: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF121212)
          : const Color(0xFFF8F7F4),
      enabledBorder: _fieldBorder(),
      focusedBorder: _fieldBorder(width: 1.5),
    ),
  );

  OutlineInputBorder _fieldBorder({double width = 1}) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: dgeGold, width: width),
  );

  Widget _action(String label, VoidCallback action) => FilledButton(
    style: FilledButton.styleFrom(
      backgroundColor: dgeGold,
      disabledBackgroundColor: _busy ? dgeGold : null,
      foregroundColor: Theme.of(context).brightness == Brightness.light
          ? Colors.white
          : const Color(0xFF211A0A),
      minimumSize: const Size.fromHeight(50),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    onPressed: _busy ? null : action,
    child: ButtonLoadingLabel(loading: _busy, label: '$label  →'),
  );
}
