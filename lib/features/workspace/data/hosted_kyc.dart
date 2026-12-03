import 'workspace_api.dart';

enum KycProvider { sumsub, metamap }

Future<KycProvider> readKycProvider(WorkspaceApi api) async {
  final config = await api.read('kyc/config');
  return switch (config?['active_provider']) {
    'sumsub' => KycProvider.sumsub,
    'metamap' => KycProvider.metamap,
    _ => throw const WorkspaceFailure('Verification provider is unavailable.'),
  };
}

Future<String> readSumsubToken(WorkspaceApi api) async {
  final response = await api.write('kyc/sumsub-token');
  final token = response?['token'];
  if (token is! String || token.trim().isEmpty) {
    throw const WorkspaceFailure('Could not start identity verification.');
  }
  return token;
}

Uri? kycWebPortal(String base) {
  final uri = Uri.tryParse(base);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  return uri.replace(
    path: '${uri.path.replaceFirst(RegExp(r'/+$'), '')}/dashboard/profile',
    queryParameters: {'tab': 'kyc'},
  );
}
