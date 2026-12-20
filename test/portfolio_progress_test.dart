import 'dart:async';
import 'dart:typed_data';

import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dge_app/features/workspace/presentation/workspace_ui.dart';
import 'package:dge_app/features/workspace/presentation/workspace_upload.dart';
import 'package:dio/dio.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('portfolio progress waits for server confirmation before Done', (
    tester,
  ) async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/'));
    addTearDown(dio.close);
    final response = Completer<void>();
    late ProgressCallback progress;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) async {
          expect(
            request.path,
            'portfolio/create_portfolio_media?portfolio_id=p',
          );
          expect(
            (request.data as FormData).files.single.value.filename,
            'tour.mp4',
          );
          progress = request.onSendProgress!;
          progress(20, 100);
          await response.future;
          handler.resolve(Response<Object?>(requestOptions: request));
        },
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceApiProvider.overrideWithValue(WorkspaceApi(dio, 'token')),
          workspaceUploadPickerProvider.overrideWithValue(
            (_) async => XFile.fromData(Uint8List(8), path: 'tour.mp4'),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: WorkspaceUpload(
              kind: WorkspaceUploadKind.portfolio,
              recordId: 'p',
              portfolioMediaKind: PortfolioMediaKind.video,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Choose File'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit File'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.text('Uploading… 20%'), findsOneWidget);
    expect(find.text('Done'), findsNothing);

    progress(100, 100);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Finishing upload…'), findsOneWidget);
    expect(find.text('Upload complete'), findsNothing);

    response.complete();
    await tester.pumpAndSettle();
    expect(find.text('Upload complete'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
  });
}
