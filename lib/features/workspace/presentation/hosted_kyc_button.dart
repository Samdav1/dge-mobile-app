import 'package:flutter/foundation.dart';
import 'package:flutter_idensic_mobile_sdk_plugin/flutter_idensic_mobile_sdk_plugin.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/button_loading_label.dart';
import '../data/hosted_kyc.dart';
import '../data/workspace_api.dart';
import 'workspace_ui.dart';

final FutureProvider<KycProvider> _kycProvider =
    FutureProvider.autoDispose<KycProvider>(
      (ref) => readKycProvider(ref.watch(workspaceApiProvider)),
      retry: (_, _) => null,
    );

class HostedKycButton extends ConsumerStatefulWidget {
  const HostedKycButton({required this.onRefresh, super.key});

  final VoidCallback onRefresh;

  @override
  ConsumerState<HostedKycButton> createState() => _HostedKycButtonState();
}

class _HostedKycButtonState extends ConsumerState<HostedKycButton>
    with WidgetsBindingObserver {
  bool _busy = false;
  bool _returningFromPortal = false;
  String? _feedback;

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
    if (state == AppLifecycleState.resumed && _returningFromPortal) {
      _returningFromPortal = false;
      widget.onRefresh();
    }
  }

  bool get _isMobile =>
      !kIsWeb &&
      const {
        TargetPlatform.android,
        TargetPlatform.iOS,
      }.contains(defaultTargetPlatform);

  Future<void> _launch(KycProvider provider) async {
    if (_busy) return;
    final native = provider == KycProvider.sumsub && _isMobile;
    final name = provider == KycProvider.sumsub ? 'Sumsub' : 'MetaMap';
    final portal = kycWebPortal(
      const String.fromEnvironment('DGE_WEB_APP_URL'),
    );
    if (!native && portal == null) {
      setState(
        () => _feedback =
            'The web verification portal is unavailable on this build.',
      );
      return;
    }

    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      final confirmed = await workspaceConfirm(
        context,
        native ? 'Continue with $name?' : 'Open DGE on the web?',
        native
            ? '$name may process your identity document and selfie.'
            : 'Sign in to DGE on the web to continue with $name.',
      );
      if (!mounted || !confirmed) return;
      if (native) {
        final api = ref.read(workspaceApiProvider);
        Future<String> refreshToken() async {
          if (!mounted || !identical(api, ref.read(workspaceApiProvider))) {
            throw const WorkspaceFailure('The signed-in session changed.');
          }
          final token = await readSumsubToken(api);
          if (!mounted || !identical(api, ref.read(workspaceApiProvider))) {
            throw const WorkspaceFailure('The signed-in session changed.');
          }
          return token;
        }

        final token = await refreshToken();
        if (!mounted || !identical(api, ref.read(workspaceApiProvider))) {
          return;
        }
        final sdk = SNSMobileSDK.init(
          token,
          refreshToken,
        ).withAnalyticsEnabled(false).build();
        final result = await sdk.launch();
        if (!mounted) return;
        widget.onRefresh();
        if (!result.success) {
          setState(
            () => _feedback =
                'Verification did not finish. Check your status or try again.',
          );
        }
      } else {
        _returningFromPortal = true;
        if (!await launchUrl(portal!, mode: LaunchMode.externalApplication)) {
          _returningFromPortal = false;
          throw const WorkspaceFailure(
            'Could not open the verification portal.',
          );
        }
      }
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _feedback = error.message);
    } on Exception {
      _returningFromPortal = false;
      if (mounted) {
        setState(() => _feedback = 'Could not start verification. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ref
            .watch(_kycProvider)
            .when(
              loading: () => const LinearProgressIndicator(),
              error: (error, _) =>
                  WorkspaceError(error, () => ref.invalidate(_kycProvider)),
              data: (provider) => FilledButton(
                style: goldLoadingStyle(loading: _busy),
                onPressed: _busy ? null : () => _launch(provider),
                child: ButtonLoadingLabel(
                  loading: _busy,
                  icon: Icons.verified_user_outlined,
                  label: 'Start Identity Verification',
                ),
              ),
            ),
        if (_feedback case final feedback?)
          Semantics(liveRegion: true, child: Text(feedback)),
        TextButton(
          onPressed: _busy ? null : widget.onRefresh,
          child: const Text('Refresh Verification Status'),
        ),
      ],
    );
  }
}
