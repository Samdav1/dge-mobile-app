import 'dart:async';
import 'dart:io';

import 'package:dge_app/app/theme/app_theme.dart';
import 'package:dge_app/features/workspace/data/wallet_receipt.dart';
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
    await tester.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final mode = ValueNotifier(ThemeMode.light);
    addTearDown(mode.dispose);
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
    addTearDown(dio.close);
    final sent = <RequestOptions>[];
    const thread = {
      'id': 'conversation-1',
      'title': 'Conversation',
      'type': 'private',
      'last_message_id': 'message-1',
      'metadataInfo': {'contract_title': 'Web Development'},
    };
    const message = {
      'id': 'message-sent',
      'content_type': 'text',
      'content': 'Hello from DGE',
      'sender_id': 'sender-1',
      'created_at': '2026-12-01T10:00:00Z',
    };
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final data = switch (options.path) {
            'conversations/conversations' => [thread, thread],
            'users/me' => {'id': 'sender-1'},
            'conversations/get_conversation_participant/conversation-1' => [
              {'user_id': 'sender-1', 'username': 'My Account'},
              {'user_id': 'other-1', 'username': 'Lara'},
            ],
            'messages/messages/single/message-1' => {
              'content': 'Escrow confirmed',
              'content_type': 'text',
              'created_at': '2026-12-01T09:00:00Z',
            },
            'messages/messages/conversation-1' =>
              sent.isNotEmpty ? [message, message] : const <WorkspaceRow>[],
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
        child: ValueListenableBuilder<ThemeMode>(
          valueListenable: mode,
          builder: (_, value, home) => MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: value,
            home: home,
          ),
          child: const Scaffold(body: WorkspaceInbox()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Escrow confirmed'), findsOneWidget);
    expect(find.text('Negotiations'), findsNothing);
    expect(find.text('Account'), findsNothing);
    expect(find.byTooltip('Inbox options'), findsNothing);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    expect(find.text('Conversation'), findsNothing);
    final jobs = find.widgetWithText(ChoiceChip, 'Jobs & Escrow');
    await tester.ensureVisible(jobs);
    await tester.pumpAndSettle();
    await tester.tap(jobs);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'lara');
    await tester.pumpAndSettle();
    expect(find.text('Lara'), findsOneWidget);
    await tester.tap(find.text('Lara'));
    await tester.pumpAndSettle();
    final drawer = find.byType(WorkspaceConversation);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(tester.getBottomLeft(drawer).dy, closeTo(680, 1));
    expect(find.byTooltip('Conversation options'), findsNothing);
    expect(find.byTooltip('Attach file'), findsOneWidget);
    expect(tester.getSize(drawer).height, greaterThan(500));
    expect(
      find.descendant(of: drawer, matching: find.text('Lara')),
      findsOneWidget,
    );
    expect(find.text('Linked contract · Web Development'), findsOneWidget);
    final composer = find.descendant(
      of: drawer,
      matching: find.byType(TextField),
    );
    await tester.enterText(composer, 'Hello from DGE');
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Send').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Send'));
    tester.view.resetViewInsets();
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
    for (final theme in [ThemeMode.light, ThemeMode.dark]) {
      mode.value = theme;
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Voice call'));
      await tester.pumpAndSettle();
      final call = find.text('DGE Space Voice');
      expect(call, findsOneWidget);
      expect(
        Theme.of(tester.element(call)).brightness,
        theme == ThemeMode.dark ? Brightness.dark : Brightness.light,
      );
      expect(
        find.text('Voice calling is unavailable in this app'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Close voice call'));
      await tester.pumpAndSettle();
      expect(drawer, findsOneWidget);
    }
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
                'wallet_type': 'earnings',
              },
            ],
            'payments/bank-account' => [
              {
                'id': 'bank-1',
                'bank_name': 'Example Bank',
                'account_name': 'Client',
              },
            ],
            'users/me' => {'username': 'Client'},
            'transactions/transactions/user/' => <Object?>[],
            'payments/deposit/history' => <Object?>[],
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
    await tester.tap(find.text('Withdraw'));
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
  test('generates a wallet receipt using the bundled font', () async {
    final font = File('assets/fonts/inter/Inter-Regular.ttf').readAsBytesSync();
    final bytes = await buildWalletReceipt([
      ('Status', 'Wallet credited'),
      ('Amount', 'NGN 5,000.00'),
    ], font.buffer.asByteData());
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    expect(bytes.length, greaterThan(1000));
  });

  testWidgets(
    'wallet confirms funding before showing a receipt and verifies banks',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
      addTearDown(dio.close);
      final writes = <RequestOptions>[];
      var verifiedPayment = false;
      var savedBank = false;
      Completer<void>? walletReadGate;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) async {
            if (request.method == 'POST') writes.add(request);
            if (request.path == 'wallets/get_user_wallet') {
              await walletReadGate?.future;
            }
            final data = switch (request.path) {
              'wallets/get_user_wallet' => [
                {
                  'balance_cents': 30000000.0,
                  'currency': 'NGN',
                  'wallet_type': 'deposit',
                },
                {
                  'balance_cents': 344943.0,
                  'currency': 'NGN',
                  'wallet_type': 'earnings',
                },
              ],
              'users/me' => {
                'username': 'Rehack',
                'referral_code': 'REFEXAMPLE',
              },
              'transactions/transactions/user/' => [
                {
                  'type': 'deposit',
                  'amount_cents': 10000000,
                  'status': 'completed',
                  'reference': 'DEPOSIT-1',
                },
                {
                  'type': 'payment',
                  'amount_cents': 383270,
                  'status': 'completed',
                },
                {
                  'type': 'deposit',
                  'amount_cents': 250000,
                  'status': 'completed',
                  'reference': 'REF-BONUS-1',
                },
              ],
              'payments/deposit/history' => [
                {
                  'monnify_reference': 'DEPOSIT-1',
                  'updated_at': '2026-11-12T19:45:00',
                },
              ],
              'payments/deposit/initiate' => {
                'deposit_id': 'deposit-1',
                'status': 'pending',
                'monnify_reference': 'DGE-REF-123',
                'amount_naira': 5000.0,
                'payment_link': 'https://example.test/checkout/',
              },
              'payments/deposit/verify/deposit-1' => {
                'verified': verifiedPayment,
                'status': verifiedPayment ? 'screened_pending' : 'pending',
              },
              'payments/banks' => {
                'banks': [
                  {'name': 'Access Bank', 'code': '044'},
                ],
              },
              'payments/bank-account/verify' => {
                'bank_name': 'Access Bank',
                'account_name': 'Example Holder',
              },
              'payments/bank-account' when request.method == 'POST' => {
                'id': 'bank-1',
              },
              'payments/bank-account' => [
                if (savedBank)
                  {
                    'id': 'bank-1',
                    'bank_name': 'Access Bank',
                    'account_name': 'Example Holder',
                    'account_number': '0123456789',
                  },
              ],
              _ => throw StateError('Unexpected mocked path: ${request.path}'),
            };
            handler.resolve(
              Response<Object?>(
                requestOptions: request,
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
          child: MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: ThemeMode.dark,
            home: const Scaffold(body: WorkspaceWallet()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('₦303,449.43'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.text('Earned: ₦2,500.00'), findsOneWidget);
      expect(find.text('+₦100,000.00'), findsOneWidget);
      expect(find.text('−₦3,832.70'), findsOneWidget);
      expect(find.text('Nov 12, 7:45 PM'), findsOneWidget);
      expect(find.text('Completed'), findsNothing);
      final topUp = find.text('Top Up');
      final actionPosition = tester.getTopLeft(topUp);
      final releaseWalletRead = Completer<void>();
      walletReadGate = releaseWalletRead;
      await tester.tap(find.byTooltip('Refresh wallet'));
      await tester.pump();
      await tester.pump();
      final line = tester.getRect(find.byType(LinearProgressIndicator));
      expect(line.height, 1);
      expect(line.width, greaterThan(240));
      expect(
        line.top - tester.getRect(find.text('Active')).bottom,
        greaterThan(8),
      );
      expect(tester.getTopLeft(topUp), actionPosition);
      releaseWalletRead.complete();
      walletReadGate = null;
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Hide balance'));
      await tester.pumpAndSettle();
      expect(find.text('₦303,449.43'), findsNothing);
      await tester.tap(find.text('Top Up'));
      await tester.pumpAndSettle();
      expect(find.text('Debit Card'), findsOneWidget);
      await tester.tap(find.text('Bank Transfer'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<BottomSheet>(find.byType(BottomSheet)).backgroundColor,
        Colors.white,
      );
      await tester.tap(find.text('₦5,000'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue to Payment'));
      await tester.pumpAndSettle();
      expect(writes.single.data, {'amount': 5000.0});
      expect(find.text('Open Secure Payment Link'), findsOneWidget);
      await tester.tap(find.text('Check Payment'));
      await tester.pumpAndSettle();
      expect(find.text('Download PDF Receipt'), findsNothing);
      verifiedPayment = true;
      await tester.tap(find.text('Check Payment'));
      await tester.pumpAndSettle();
      expect(
        find.text('Payment received. Wallet credit pending review.'),
        findsOneWidget,
      );
      expect(find.text('Download PDF Receipt'), findsOneWidget);
      final done = find.text('Done');
      await tester.ensureVisible(done);
      await tester.pumpAndSettle();
      await tester.tap(done.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Withdraw'));
      await tester.pumpAndSettle();
      expect(find.text('No bank accounts saved yet.'), findsOneWidget);
      await tester.tap(find.text('Add Bank Account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select your bank'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Access Bank'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '0123456789');
      final save = find.text('Save Account');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save.hitTestable());
      await tester.pumpAndSettle();
      expect(writes.last.path, 'payments/bank-account/verify');
      expect(writes.last.data, {
        'account_number': '0123456789',
        'bank_code': '044',
      });
      savedBank = true;
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(writes.last.path, 'payments/bank-account');
      expect(find.text('Example Holder · •••• 6789'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

extension on List<RequestOptions> {
  Map<String, String> addAndReturn(RequestOptions request) {
    add(request);
    return {'id': 'message-1'};
  }
}
