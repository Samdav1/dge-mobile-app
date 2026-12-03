import 'package:dge_app/features/workspace/data/hosted_kyc.dart';
import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dge_app/features/workspace/presentation/hosted_kyc_button.dart';
import 'package:dge_app/features/workspace/presentation/workspace_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test(
    'web verification uses the frontend profile route without credentials',
    () {
      final uri = kycWebPortal('https://dge.example/');
      expect(uri?.path, '/dashboard/profile');
      expect(uri?.queryParameters, {'tab': 'kyc'});
      expect(kycWebPortal('http://dge.example'), isNull);
      expect(kycWebPortal('https://user@dge.example'), isNull);
      expect(kycWebPortal('https://dge.example/?token=secret'), isNull);
    },
  );

  testWidgets(
    'native Sumsub gets its token only after consent and reloads status',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
      addTearDown(dio.close);
      final requests = <RequestOptions>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            handler.resolve(
              Response<Object?>(
                requestOptions: options,
                statusCode: 200,
                data: options.path == 'kyc/config'
                    ? {'active_provider': 'sumsub'}
                    : {'token': 'synthetic-sdk-token'},
              ),
            );
          },
        ),
      );

      const channel = MethodChannel(
        'sumsub.com/flutter_idensic_mobile_sdk_plugin',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      MethodCall? launch;
      messenger.setMockMethodCallHandler(channel, (call) async {
        launch = call;
        return {'success': true, 'status': 'Pending'};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      var refreshes = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workspaceApiProvider.overrideWithValue(
              WorkspaceApi(dio, 'app-token'),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(body: HostedKycButton(onRefresh: () => refreshes++)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start Identity Verification'));
      await tester.pumpAndSettle();
      expect(requests.map((request) => request.path), ['kyc/config']);
      expect(launch, isNull);
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      expect(requests.last.path, 'kyc/sumsub-token');
      expect(requests.last.method, 'POST');
      expect(launch?.method, 'onLaunchSDK');
      expect(refreshes, 1);
    },
  );
}
