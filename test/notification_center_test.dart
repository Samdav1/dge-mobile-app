import 'dart:async';
import 'dart:convert';

import 'package:dge_app/features/workspace/data/notification_socket.dart';
import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dge_app/features/workspace/presentation/notification_center.dart';
import 'package:dge_app/features/workspace/presentation/notification_feed.dart';
import 'package:dge_app/features/workspace/presentation/workspace_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('push updates the badge during a fetch and ignores duplicates', (
    tester,
  ) async {
    final socket = StreamController<NotificationSocketEvent>();
    addTearDown(socket.close);
    final initial = Completer<List<WorkspaceRow>>();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/'));
    addTearDown(dio.close);
    var fetches = 0;
    const newRow = {
      'id': 'push',
      'message': 'A new offer arrived.',
      'type': 'general',
      'created_at': '2026-12-12T14:00:00Z',
    };
    const history = {
      'id': 'existing',
      'message': 'An existing notification.',
      'is_read': false,
    };
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) async {
          final rows = ++fetches == 1
              ? await initial.future
              : [
                  history,
                  newRow,
                  {'id': 'missed', 'message': 'Missed an alert'},
                ];
          handler.resolve(
            Response<Object?>(requestOptions: request, data: rows),
          );
        },
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceApiProvider.overrideWithValue(WorkspaceApi(dio, 'token')),
          notificationSocketProvider.overrideWith((ref) => socket.stream),
        ],
        child: MaterialApp(
          home: Scaffold(body: NotificationBell(onPressed: () {})),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(fetches, 1);
    socket.add((notification: null));
    await tester.pump();
    expect(fetches, 1);
    final push = decodeNotificationEvent(
      jsonEncode({'action': 'notification', 'notification': newRow}),
    )!;
    expect(push.notification?.read, isFalse);
    expect(decodeNotificationEvent('{"action":"message"}'), isNull);
    expect(
      decodeNotificationEvent('{"action":"notification","notification":{}}'),
      isNull,
    );
    socket.add(push);
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    expect(fetches, 1);

    initial.complete([history]);
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    socket.add(push);
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    expect(fetches, 1);

    socket.add((notification: null));
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);
    expect(fetches, 2);
  });

  testWidgets('notification counter follows read and delete actions', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/'));
    addTearDown(dio.close);
    final rows = <WorkspaceRow>[
      {
        'id': 'ride',
        'message': 'Your driver is on the way.',
        'created_at': '2026-12-12T14:00:00Z',
        'is_read': false,
        'metadataInfo': {'type': 'ride_accepted'},
      },
      {
        'id': 'account',
        'message': 'Account details updated.',
        'created_at': '2026-12-11T14:00:00Z',
        'is_read': false,
      },
      {'id': 'old', 'message': 'Welcome to DGE.', 'is_read': true},
    ];
    final changes = <String>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          Object? data;
          if (request.method == 'GET') {
            expect(request.path, 'notifications/notifications/');
            data = rows.map(WorkspaceRow.of).toList();
          } else {
            changes.add('${request.method} ${request.path}');
            if (request.method == 'PUT') rows.first['is_read'] = true;
            if (request.method == 'DELETE') {
              rows.removeWhere((row) => row['id'] == 'account');
            }
          }
          handler.resolve(
            Response<Object?>(requestOptions: request, data: data),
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
          home: Scaffold(
            body: Builder(
              builder: (context) => NotificationBell(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => const NotificationCenter(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unread (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to DGE.'), findsNothing);

    await tester.tap(find.text('Your driver is on the way.'));
    await tester.pumpAndSettle();
    expect(find.text('Notification Details'), findsOneWidget);
    expect(find.text('View Ride'), findsOneWidget);
    expect(changes, ['PUT notifications/notifications/ride/read']);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Unread (1)'), findsOneWidget);
    expect(find.text('Your driver is on the way.'), findsNothing);

    await tester.tap(find.text('Account details updated.'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete notification'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Notification Details'), findsNothing);
    expect(find.text('You’re all caught up'), findsOneWidget);
    expect(changes.last, 'DELETE notifications/notifications/account');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
    rows.addAll([
      for (var i = 0; i < 105; i++)
        {'id': 'new-$i', 'message': 'New notification $i', 'is_read': false},
    ]);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('99+'), findsOneWidget);
  });
}
