import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../domain/entities/auth_failure.dart';

typedef GoogleCredential = ({String idToken, String email});

final googleIdentityProvider = Provider<Future<GoogleCredential?> Function()>(
  (_) => _authenticate,
);

const _serverClientId = String.fromEnvironment('DGE_GOOGLE_SERVER_CLIENT_ID');
const _iosClientId = String.fromEnvironment('DGE_GOOGLE_IOS_CLIENT_ID');
Future<void>? _initialization;

Future<GoogleCredential?> _authenticate() async {
  final ios = defaultTargetPlatform == TargetPlatform.iOS;
  if (kIsWeb ||
      (!ios && defaultTargetPlatform != TargetPlatform.android) ||
      _serverClientId.isEmpty ||
      (ios && _iosClientId.isEmpty)) {
    throw const AuthFailure('Google sign-in is unavailable on this build.');
  }
  final signIn = GoogleSignIn.instance;
  try {
    await (_initialization ??= signIn.initialize(
      clientId: ios ? _iosClientId : null,
      serverClientId: _serverClientId,
    ));
    final account = await signIn.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw const AuthFailure('Google could not confirm your account.');
    }
    return (idToken: idToken, email: account.email);
  } on GoogleSignInException catch (error) {
    if (error.code == GoogleSignInExceptionCode.canceled) return null;
    throw const AuthFailure(
      'Could not sign in with Google. Try again in a moment.',
    );
  }
}
