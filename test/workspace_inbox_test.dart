import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dge_app/features/workspace/presentation/inbox_page.dart';
import 'package:dge_app/features/workspace/presentation/workspace_ui.dart';
import 'package:dge_app/features/workspace/presentation/wallet_page.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('opens a conversation and refreshes after sending text', (
    tester,
  ) async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
    addTearDown(dio.close);
    final sent = <RequestOptions>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final data = switch (options.path) {
            'conversations/conversations' => [
              {
                'id': 'conversation-1',
                'title': 'Service discussion',
                'type': 'private',
              },
            ],
            'users/me' => {'id': 'sender-1'},
            'messages/messages/conversation-1' => [
              if (sent.isNotEmpty)
                {
                  'content_type': 'text',
                  'content': 'Hello from DGE',
                  'created_at': '2026-12-01T10:00:00Z',
                },
            ],
            'messages/messages/' => sent.addAndReturn(options),
            _ => throw StateError('Unexpected mocked path: ${options.path}'),
          };
          handler.resolve(
            Response<Object?>(
              requestOptions: options,
              data: data,
              statusCode: 200,
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceApiProvider.overrideWithValue(WorkspaceApi(dio, 'token')),
        ],
        child: const MaterialApp(
          home: Scaffold(body: WorkspaceInbox(actions: [])),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Service discussion'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Hello from DGE');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(sent.single.uri.path, '/v1/messages/messages/');
    expect(sent.single.headers['Authorization'], 'Bearer token');
    expect(sent.single.data, {
      'content': 'Hello from DGE',
      'content_type': 'text',
      'conversation_id': 'conversation-1',
      'sender_id': 'sender-1',
    });
    expect(find.text('Hello from DGE'), findsOneWidget);
  });
  testWidgets('asks for confirmation before submitting a withdrawal', (
    tester,
  ) async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
    addTearDown(dio.close);
    final sent = <RequestOptions>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final data = switch (options.path) {
            'wallets/get_user_wallet' => [
              {
                'balance_cents': 200000,
                'currency': 'NGN',
                'wallet_type': 'main',
              },
            ],
            'payments/bank-account' => [
              {
                'id': 'bank-1',
                'bank_name': 'Example Bank',
                'account_name': 'Client',
              },
            ],
            'payments/withdrawal/request' => sent.addAndReturn(options),
            _ => throw StateError('Unexpected mocked path: ${options.path}'),
          };
          handler.resolve(
            Response<Object?>(
              requestOptions: options,
              data: data,
              statusCode: 200,
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceApiProvider.overrideWithValue(WorkspaceApi(dio, 'token')),
        ],
        child: const MaterialApp(home: Scaffold(body: WorkspaceWallet())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Withdraw or Manage Banks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Example Bank'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '120.50');
    await tester.tap(find.text('Review Withdrawal'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(sent.single.data, {'amount': 120.50, 'bank_account_id': 'bank-1'});
  });
}

extension on List<RequestOptions> {
  Map<String, String> addAndReturn(RequestOptions request) {
    add(request);
    return {'id': 'message-1'};
  }
}
