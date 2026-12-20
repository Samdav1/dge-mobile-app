import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../workspace/data/workspace_api.dart';
import '../../workspace/presentation/workspace_ui.dart';
import 'auth_controller.dart';

enum EmailVerificationStatus { unverified, verified, google }

final emailVerificationProvider = FutureProvider<EmailVerificationStatus?>((
  ref,
) async {
  final session = ref.watch(
    authControllerProvider.select((state) => state.session),
  );
  if (session == null) return null;
  final account = await ref.watch(workspaceApiProvider).read('users/me');
  return switch (account) {
    {'email_verified': true} => EmailVerificationStatus.verified,
    {'google_auth': true} => EmailVerificationStatus.google,
    {'email_verified': false} => EmailVerificationStatus.unverified,
    _ => null,
  };
}, retry: (_, _) => null);

Future<void> showEmailVerificationReminder(
  BuildContext context, {
  bool linkSent = false,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  barrierColor: Colors.black.withValues(alpha: .56),
  useRootNavigator: false,
  builder: (_) => _EmailVerificationDialog(linkSent: linkSent),
);

class _EmailVerificationDialog extends StatefulWidget {
  const _EmailVerificationDialog({required this.linkSent});

  final bool linkSent;

  @override
  State<_EmailVerificationDialog> createState() =>
      _EmailVerificationDialogState();
}

class _EmailVerificationDialogState extends State<_EmailVerificationDialog> {
  late bool _linkSent = widget.linkSent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    void close() => Navigator.pop(context);

    return Dialog(
      alignment: Alignment.center,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      constraints: const BoxConstraints(maxWidth: 380),
      backgroundColor: dark ? Colors.black : Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: SingleChildScrollView(
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_linkSent)
                    Center(
                      child: CircleAvatar(
                        radius: 28,
                        backgroundColor: dark
                            ? const Color(0xFF164C33)
                            : const Color(0xFFECFDF5),
                        child: const CircleAvatar(
                          radius: 16,
                          backgroundColor: Color(0xFF047857),
                          child: Icon(Icons.check_rounded, color: Colors.white),
                        ),
                      ),
                    )
                  else
                    Center(
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: dgeGold.withValues(alpha: dark ? .2 : .14),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: const Icon(
                          Icons.mark_email_unread_outlined,
                          color: dgeGold,
                          size: 26,
                        ),
                      ),
                    ),
                  const SizedBox(height: 14),
                  Semantics(
                    header: true,
                    liveRegion: _linkSent,
                    child: Text(
                      _linkSent
                          ? 'Verification email sent'
                          : 'Verify your email',
                      style: theme.textTheme.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _linkSent
                        ? 'Check your inbox or spam folder and open the '
                              'verification link.'
                        : 'Confirm your email address to use features '
                              'that require verification.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 22),
                  Theme(
                    data: theme.copyWith(
                      filledButtonTheme: FilledButtonThemeData(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      textButtonTheme: TextButtonThemeData(
                        style: TextButton.styleFrom(
                          foregroundColor: colors.onSurface,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!widget.linkSent)
                          Visibility(
                            maintainState: true,
                            visible: !_linkSent,
                            child: _VerificationActions(
                              onVerified: Navigator.pop,
                              onSent: () => setState(() => _linkSent = true),
                            ),
                          ),
                        if (_linkSent) ...[
                          FilledButton(
                            onPressed: close,
                            child: const Text('Done'),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ],
                    ),
                  ),
                  if (!_linkSent)
                    TextButton(
                      onPressed: close,
                      style: TextButton.styleFrom(
                        foregroundColor: colors.onSurfaceVariant,
                      ),
                      child: const Text('Cancel'),
                    ),
                ],
              ),
            ),
            PositionedDirectional(
              top: 8,
              end: 8,
              child: IconButton(
                onPressed: close,
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EmailVerificationStatusCard extends ConsumerWidget {
  const EmailVerificationStatusCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(emailVerificationProvider);
    if (!status.hasValue) {
      if (!status.hasError) return const SizedBox.shrink();
      return OutlinedButton.icon(
        onPressed: () => ref.invalidate(emailVerificationProvider),
        icon: const Icon(Icons.refresh),
        label: const Text('Retry email status'),
      );
    }
    if (status.value == null) return const SizedBox.shrink();
    final unverified = status.value == EmailVerificationStatus.unverified;
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              spacing: 8,
              children: [
                Icon(
                  unverified
                      ? Icons.mark_email_unread_outlined
                      : Icons.verified_outlined,
                  color: dgeGold,
                ),
                Expanded(
                  child: Text(switch (status.value) {
                    EmailVerificationStatus.unverified =>
                      'Email verification required',
                    EmailVerificationStatus.google => 'Signed in with Google',
                    _ => 'Email verified',
                  }, style: theme.textTheme.titleSmall),
                ),
              ],
            ),
            if (unverified) ...[
              const SizedBox(height: 8),
              _VerificationActions(
                onSent: () => unawaited(
                  showEmailVerificationReminder(context, linkSent: true),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _VerificationActions extends ConsumerStatefulWidget {
  const _VerificationActions({required this.onSent, this.onVerified});

  final VoidCallback onSent;
  final void Function(BuildContext context)? onVerified;

  @override
  ConsumerState<_VerificationActions> createState() =>
      _VerificationActionsState();
}

class _VerificationActionsState extends ConsumerState<_VerificationActions>
    with WidgetsBindingObserver {
  bool _sending = false;
  bool _checking = false;
  bool _sent = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check(quiet: true));
  }

  Future<void> _send() async {
    if (_sending || _checking) return;
    setState(() {
      _sending = true;
      _message = null;
    });
    try {
      await ref.read(workspaceApiProvider).write('users/send_email_token');
      if (!mounted) return;
      setState(() => _sent = true);
      if (ModalRoute.isCurrentOf(context) != false) widget.onSent();
    } on WorkspaceFailure {
      if (mounted) {
        setState(
          () => _message =
              'Could not send a verification link. '
              'Wait a moment and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _check({bool quiet = false}) async {
    if (_sending || _checking) return;
    setState(() => _checking = true);
    try {
      final status = await ref.refresh(emailVerificationProvider.future);
      if (!mounted) return;
      if (status == EmailVerificationStatus.verified ||
          status == EmailVerificationStatus.google) {
        if (ModalRoute.isCurrentOf(context) != false) {
          widget.onVerified?.call(context);
        }
      } else if (!quiet) {
        setState(() => _message = 'Your email has not been verified yet.');
      }
    } on WorkspaceFailure {
      if (mounted && !quiet) {
        setState(
          () => _message = 'Could not check your email status. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FilledButton(
        style: goldLoadingStyle(loading: _sending),
        onPressed: _sending || _checking ? null : _send,
        child: ButtonLoadingLabel(
          label: _sent ? 'Resend verification link' : 'Send verification link',
          loading: _sending,
        ),
      ),
      TextButton(
        onPressed: _sending || _checking ? null : _check,
        child: ButtonLoadingLabel(
          label: 'I’ve verified my email',
          loading: _checking,
          filled: false,
        ),
      ),
      if (_message case final message?)
        Semantics(liveRegion: true, child: Text(message)),
    ],
  );
}
