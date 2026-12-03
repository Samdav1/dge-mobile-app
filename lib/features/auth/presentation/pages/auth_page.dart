import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/button_loading_label.dart';
import '../../../../core/widgets/dge_app_bar.dart';
import '../../../ecosystem/presentation/ecosystem_page.dart';
import '../../domain/entities/auth_failure.dart';
import '../auth_controller.dart';
import '../auth_state.dart';
import '../password_rules.dart';
import 'auth_drawer_scaffold.dart';
import 'password_recovery_page.dart';
import 'sign_in_feedback.dart';

class AuthPage extends ConsumerStatefulWidget {
  const AuthPage({super.key});

  @override
  ConsumerState<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends ConsumerState<AuthPage> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _usernameController = TextEditingController();
  final _referralController = TextEditingController();
  final _confirmationController = TextEditingController();

  bool _showingSignInResult = false;

  void _openRecovery() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            PasswordRecoveryPage(initialEmail: _emailController.text),
      ),
    );
  }

  Future<void> _signIn() async {
    if (_showingSignInResult) return;
    final identifier = _emailController.text.trim();
    final controller = ref.read(authControllerProvider.notifier);
    setState(() => _showingSignInResult = true);
    try {
      final issue = await controller.login(
        identifier,
        _passwordController.text,
      );
      if (!mounted) return;
      if (ref.read(authControllerProvider).session == null) {
        if (issue == SignInIssue.credentials) _passwordController.clear();
        final action = await showModalBottomSheet<SignInRecovery>(
          context: context,
          backgroundColor: authDrawerBackground(context),
          showDragHandle: true,
          useSafeArea: true,
          isScrollControlled: true,
          builder: (_) => SignInFailureDrawer(issue ?? SignInIssue.service),
        );
        if (mounted && action == SignInRecovery.reset) _openRecovery();
        return;
      }
      _passwordController.clear();
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: authDrawerBackground(context),
        showDragHandle: true,
        useSafeArea: true,
        isScrollControlled: true,
        isDismissible: false,
        enableDrag: false,
        builder: (_) => SignInSuccessDrawer(
          identifier: identifier,
          switchAccount: () async {
            await controller.logout();
            if (!mounted || ref.read(authControllerProvider).session != null) {
              return false;
            }
            _emailController.clear();
            return true;
          },
        ),
      );
    } finally {
      if (mounted) setState(() => _showingSignInResult = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(ref.read(authControllerProvider.notifier).restore());
      }
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _usernameController.dispose();
    _confirmationController.dispose();
    _referralController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final compact = size.width < 600;
    final authState = ref.watch(authControllerProvider);
    final authController = ref.read(authControllerProvider.notifier);

    if (authState.session != null && !_showingSignInResult) {
      return const EcosystemPage();
    }
    final isRegister = authState.mode == AuthMode.register;

    return AuthDrawerScaffold(
      compactHero: isRegister,
      onBack: isRegister
          ? () => authController.switchMode(AuthMode.login)
          : null,
      drawer: (context, minHeight) => _AuthCard(
        minHeight: minHeight,
        mode: authState.mode,
        compact: compact,
        showPassword: authState.isPasswordVisible,
        confirmPassword: authState.isConfirmPasswordVisible,
        agreeToTerms: authState.agreedToTerms,
        emailController: _emailController,
        passwordController: _passwordController,
        onPasswordVisibilityChanged: authController.togglePasswordVisibility,
        onConfirmVisibilityChanged:
            authController.toggleConfirmPasswordVisibility,
        onTermsChanged: (value) =>
            authController.setTermsAgreement(value: value ?? false),
        onModeChanged: authController.switchMode,
        usernameController: _usernameController,
        referralController: _referralController,
        confirmationController: _confirmationController,
        submitting: authState.isSubmitting || _showingSignInResult,
        message: _showingSignInResult ? null : authState.message,
        onReset: _openRecovery,
        onSubmit: () async {
          FocusScope.of(context).unfocus();
          if (!isRegister) {
            await _signIn();
            return;
          }
          await authController.register(
            username: _usernameController.text,
            email: _emailController.text,
            password: _passwordController.text,
            confirmation: _confirmationController.text,
            referralCode: _referralController.text,
          );
          if (mounted &&
              ref.read(authControllerProvider).mode == AuthMode.login) {
            _passwordController.clear();
            _confirmationController.clear();
            _referralController.clear();
          }
        },
      ),
    );
  }
}

class _AuthCard extends StatelessWidget {
  const _AuthCard({
    required this.mode,
    required this.compact,
    required this.minHeight,
    required this.showPassword,
    required this.confirmPassword,
    required this.agreeToTerms,
    required this.emailController,
    required this.passwordController,
    required this.onPasswordVisibilityChanged,
    required this.onConfirmVisibilityChanged,
    required this.onTermsChanged,
    required this.onModeChanged,
    required this.onSubmit,
    required this.onReset,
    required this.usernameController,
    required this.referralController,
    required this.confirmationController,
    required this.submitting,
    required this.message,
  });

  final AuthMode mode;
  final bool compact;
  final double minHeight;
  final bool showPassword;
  final bool confirmPassword;
  final bool agreeToTerms;
  final TextEditingController emailController;
  final TextEditingController passwordController;
  final VoidCallback onPasswordVisibilityChanged;
  final VoidCallback onConfirmVisibilityChanged;
  final ValueChanged<bool?> onTermsChanged;
  final ValueChanged<AuthMode> onModeChanged;
  final VoidCallback onSubmit;
  final VoidCallback onReset;
  final TextEditingController usernameController;
  final TextEditingController referralController;
  final TextEditingController confirmationController;
  final bool submitting;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final isRegister = mode == AuthMode.register;

    final colors = Theme.of(context).colorScheme;
    const fieldGap = SizedBox(height: 10);
    return Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: EdgeInsets.fromLTRB(
        compact ? (isRegister ? 16 : 24) : 34,
        isRegister ? 16 : 22,
        compact ? (isRegister ? 16 : 24) : 34,
        12 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      child: IntrinsicHeight(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Image.asset(
                'assets/auth/dge-logo.png',
                height: 36,
                fit: BoxFit.contain,
                semanticLabel: 'DGE',
              ),
            ),
            const SizedBox(height: 12),
            Text(
              isRegister ? 'Create Account' : 'Login Account',
              textAlign: isRegister ? TextAlign.start : TextAlign.center,
              style: TextStyle(
                color: colors.onSurface,
                fontSize: 18,
                height: 1.2,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (isRegister) ...[
              const SizedBox(height: 16),
              _AuthField(
                label: 'Username',
                hint: 'Enter username',
                controller: usernameController,
              ),
              fieldGap,
              _AuthField(
                label: 'Email Address',
                hint: 'Enter email address',
                controller: emailController,
                keyboardType: TextInputType.emailAddress,
              ),
              fieldGap,
              _AuthField(
                label: 'Password',
                hint: 'Enter password',
                controller: passwordController,
                obscureText: !showPassword,
                suffix: IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: onPasswordVisibilityChanged,
                  icon: Icon(
                    showPassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 18,
                    color: const Color(0xFF98A2B3),
                  ),
                ),
              ),
              _PasswordStrength(controller: passwordController),
              fieldGap,
              _AuthField(
                label: 'Confirm Password',
                hint: 'Confirm password',
                controller: confirmationController,
                obscureText: !confirmPassword,
                suffix: IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: onConfirmVisibilityChanged,
                  icon: Icon(
                    confirmPassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 18,
                    color: const Color(0xFF98A2B3),
                  ),
                ),
              ),
              ListenableBuilder(
                listenable: Listenable.merge([
                  passwordController,
                  confirmationController,
                ]),
                builder: (context, _) {
                  if (confirmationController.text.isEmpty) {
                    return const SizedBox.shrink();
                  }
                  final matches =
                      passwordController.text == confirmationController.text;
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      matches ? 'Passwords match' : 'Passwords do not match',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: matches ? colors.primary : colors.error,
                      ),
                    ),
                  );
                },
              ),
              fieldGap,
              _AuthField(
                label: 'Referral Code (Optional)',
                hint: 'E.g. DGE-LAGOS-88',
                controller: referralController,
                textCapitalization: TextCapitalization.characters,
              ),
              fieldGap,
              _TermsCheckbox(value: agreeToTerms, onChanged: onTermsChanged),
            ] else ...[
              const SizedBox(height: 18),
              _AuthField(
                label: 'Email or username',
                hint: 'Enter email address or username',
                controller: emailController,
                prefix: const Icon(
                  Icons.mail_outline,
                  size: 17,
                  color: Color(0xFF98A2B3),
                ),
              ),
              const SizedBox(height: 14),
              _AuthField(
                label: 'Password',
                hint: 'Enter password',
                controller: passwordController,
                obscureText: !showPassword,
                prefix: const Icon(
                  Icons.lock_outline,
                  size: 17,
                  color: Color(0xFF98A2B3),
                ),
                suffix: IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: onPasswordVisibilityChanged,
                  icon: Icon(
                    showPassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 18,
                    color: const Color(0xFF98A2B3),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: submitting ? null : onReset,
                  style: TextButton.styleFrom(
                    foregroundColor: dgeGold,
                    textStyle: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: const Text('Forgot Password?'),
                ),
              ),
            ],
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: dgeGold,
                ),
                child: FilledButton(
                  onPressed: submitting ? null : onSubmit,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    foregroundColor:
                        Theme.of(context).brightness == Brightness.light
                        ? Colors.white
                        : const Color(0xFF19160E),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  child: ButtonLoadingLabel(
                    loading: submitting,
                    label: isRegister ? 'Create Account  →' : 'Login',
                  ),
                ),
              ),
            ),
            if (message case final text?)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Semantics(
                  liveRegion: true,
                  child: Text(text, style: TextStyle(color: colors.onSurface)),
                ),
              ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    isRegister ? 'OR SIGN UP WITH' : 'OR CONTINUE WITH',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ),
                const Expanded(child: Divider()),
              ],
            ),
            const SizedBox(height: 12),
            Tooltip(
              message: 'Google sign-in is unavailable on this build.',
              child: OutlinedButton.icon(
                onPressed: null,
                style: ButtonStyle(
                  foregroundColor: WidgetStatePropertyAll(colors.onSurface),
                  side: WidgetStatePropertyAll(
                    BorderSide(color: colors.outlineVariant),
                  ),
                ),
                icon: Image.asset(
                  'assets/auth/google-g.png',
                  width: 17,
                  height: 17,
                  excludeFromSemantics: true,
                ),
                label: Text(
                  isRegister ? 'Sign up with Google' : 'Continue with Google',
                ),
              ),
            ),
            if (isRegister) fieldGap else const Spacer(),
            if (!isRegister)
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    "Don't have an account yet?",
                    style: TextStyle(color: Color(0xFF98A2B3), fontSize: 10),
                  ),
                  TextButton(
                    onPressed: () => onModeChanged(AuthMode.register),
                    style: TextButton.styleFrom(
                      foregroundColor: dgeGold,
                      textStyle: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: const Text('Create Account'),
                  ),
                ],
              )
            else
              TextButton(
                onPressed: () => onModeChanged(AuthMode.login),
                style: TextButton.styleFrom(foregroundColor: dgeGold),
                child: const Text('Existing account? Sign in'),
              ),
          ],
        ),
      ),
    );
  }
}

class _PasswordStrength extends StatelessWidget {
  const _PasswordStrength({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final password = controller.text;
      if (password.isEmpty) return const SizedBox.shrink();

      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final green = theme.brightness == Brightness.dark
          ? const Color(0xFF80DBA0)
          : const Color(0xFF177D47);
      final checks = [
        for (final (label, check) in passwordRules) (label, check(password)),
      ];
      final passed = checks.where((check) => check.$2).length;
      final (strength, tone) = switch (passed) {
        5 => ('Strong', green),
        >= 3 => ('Medium', colors.primary),
        _ => ('Weak', colors.error),
      };

      return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.light
              ? colors.surfaceContainerLow
              : const Color(0xFF121212),
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              children: [
                Text('Password strength', style: theme.textTheme.labelMedium),
                Text(
                  strength,
                  style: theme.textTheme.labelMedium?.copyWith(color: tone),
                ),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: passed / checks.length,
              color: passed == checks.length ? green : dgeGold,
              borderRadius: BorderRadius.circular(4),
              semanticsLabel: 'Password strength',
            ),
            const SizedBox(height: 8),
            for (var index = 0; index < checks.length; index += 2)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (label, met) in checks.skip(index).take(2))
                      Expanded(
                        child: Semantics(
                          label: met ? '$label, met' : '$label, unmet',
                          excludeSemantics: true,
                          child: Row(
                            children: [
                              Icon(
                                met ? Icons.check : Icons.close,
                                size: 13,
                                color: met ? green : colors.onSurfaceVariant,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  label,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: met
                                        ? green
                                        : colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                          ),
                        ),
                      ),
                    if (index + 1 == checks.length) const Spacer(),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _AuthField extends StatelessWidget {
  const _AuthField({
    required this.label,
    required this.hint,
    this.controller,
    this.prefix,
    this.suffix,
    this.obscureText = false,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.none,
  });

  final TextEditingController? controller;
  final String label;
  final String hint;
  final Widget? prefix;
  final Widget? suffix;
  final bool obscureText;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final light = theme.brightness == Brightness.light;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: colors.onSurface,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 5),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 42),
          child: TextField(
            controller: controller,
            obscureText: obscureText,
            keyboardType: keyboardType,
            textCapitalization: textCapitalization,
            style: TextStyle(
              color: light ? Colors.black : Colors.white,
              fontSize: 12,
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(
                color: light
                    ? const Color(0xFF646464)
                    : const Color(0xFFD0D0D0),
                fontSize: 11,
              ),
              prefixIcon: prefix,
              suffixIcon: suffix,
              filled: true,
              fillColor: light
                  ? const Color(0xFFF8F7F4)
                  : const Color(0xFF121212),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 13,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: light ? dgeGold : colors.outlineVariant,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: light ? dgeGold : colors.primary,
                  width: 1.5,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TermsCheckbox extends StatelessWidget {
  const _TermsCheckbox({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 18,
          height: 18,
          child: Checkbox(
            value: value,
            onChanged: onChanged,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(3),
            ),
            activeColor: dgeGold,
            checkColor: Colors.white,
            side: const BorderSide(color: dgeGold),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'I agree to the Terms of Service and Privacy Policy',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
        ),
      ],
    );
  }
}
