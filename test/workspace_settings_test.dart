import 'package:dge_app/app/theme/app_theme.dart';
import 'package:dge_app/features/auth/presentation/email_verification.dart';
import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dge_app/features/workspace/presentation/profile_page.dart';
import 'package:dge_app/features/workspace/presentation/support_page.dart';
import 'package:dge_app/features/workspace/presentation/workspace_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() async {
    final inter = FontLoader('Inter');
    for (final face in ['Regular', 'Medium', 'SemiBold', 'Bold', 'Italic']) {
      inter.addFont(rootBundle.load('assets/fonts/inter/Inter-$face.ttf'));
    }
    await inter.load();
  });
  testWidgets(
    'profile tabs render live records and save from the fixed footer',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 660));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
      addTearDown(dio.close);
      var firstName = 'Sam';
      var verificationEmails = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            final data = switch ((request.method, request.path)) {
              ('GET', 'profile/get_profile') => {
                'first_name': firstName,
                'last_name': 'David',
                'city': 'Lagos',
              },
              ('PATCH', 'profile/update_profile') => {
                'first_name': firstName = (request.data as FormData).fields
                    .firstWhere((entry) => entry.key == 'first_name')
                    .value,
              },
              ('POST', 'users/send_email_token') => {
                'sent': ++verificationEmails,
              },
              ('GET', 'portfolio/get_user_portfolio') => {
                'id': 'portfolio-1',
                'title': 'Service Portfolio',
                'category': 'technology',
                'media_files': [
                  {'media_type': 'image/jpeg', 'processed': true},
                ],
              },
              ('GET', 'kyc/get_user_kyc') => {
                'status': 'verified',
                'kyc_provider': 'sumsub',
                'sumsub_applicant_id': 'ref-abc',
              },
              ('GET', 'drivers/me') => {
                'license_status': 'verified',
                'status': 'active',
                'rank': 'standard',
                'successful_rides': 49,
                'total_rides': 50,
                'vehicle_type': 'car',
                'license_number': 'DL123',
              },
              _ => throw StateError('Unexpected endpoint ${request.path}'),
            };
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
            emailVerificationProvider.overrideWith(
              (_) async => EmailVerificationStatus.unverified,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: ThemeMode.dark,
            home: WorkspaceProfile(onBookRide: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in [
        'Send verification link',
        'Resend verification link',
      ]) {
        final send = find.text(label);
        await tester.ensureVisible(send);
        await tester.tap(send);
        await tester.pumpAndSettle();
        expect(find.text('Verification email sent'), findsOneWidget);
        expect(find.byType(Dialog), findsOneWidget);
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
      }
      expect(verificationEmails, 2);
      expect(find.text('Personal Details'), findsOneWidget);
      expect(find.text('Sam David'), findsOneWidget);
      final first = find.widgetWithText(TextField, 'Sam');
      await tester.enterText(first, 'Samuel');
      final save = find.text('Save Changes');
      expect(save.hitTestable(), findsOneWidget);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(firstName, 'Samuel');
      expect(find.text('Samuel David'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Portfolio'));
      await tester.pumpAndSettle();
      expect(find.text('Service Portfolio'), findsOneWidget);
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.text('Update Portfolio').hitTestable(), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'KYC'));
      await tester.pumpAndSettle();
      expect(find.text('Status · Verified'), findsOneWidget);
      expect(
        find.byTooltip('Copy Applicant / Verification ID'),
        findsOneWidget,
      );
      await tester.tap(find.text('Continue to Driver Settings'));
      await tester.pumpAndSettle();
      expect(find.text('98%'), findsOneWidget);
      expect(find.text('Vehicle & License Information'), findsOneWidget);
      expect(find.text('Save Driver Profile').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('active profile tabs are readable in ${mode.name} mode', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 660));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
      addTearDown(dio.close);
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) => handler.resolve(
            Response<Object?>(
              requestOptions: request,
              data: <String, Object?>{},
            ),
          ),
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
            themeMode: mode,
            home: const WorkspaceProfile(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      void expectReadable(String label) {
        final chip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, label),
        );
        final textColor = chip.labelStyle!.color!;
        final fill = chip.selectedColor!;
        final textLuminance = textColor.computeLuminance();
        final fillLuminance = fill.computeLuminance();
        final ratio = textLuminance > fillLuminance
            ? (textLuminance + .05) / (fillLuminance + .05)
            : (fillLuminance + .05) / (textLuminance + .05);
        expect(chip.selected, isTrue);
        expect((chip.avatar! as Icon).color, textColor);
        expect(ratio, greaterThanOrEqualTo(4.5));
      }

      expectReadable('Profile');
      await tester.tap(find.widgetWithText(ChoiceChip, 'Portfolio'));
      await tester.pumpAndSettle();
      expectReadable('Portfolio');
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Profile'))
            .selected,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('creates, filters, and opens a support ticket on a small phone', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 660));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
    addTearDown(dio.close);
    WorkspaceRow? created;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          final data = switch ((request.method, request.path)) {
            ('GET', 'support/support-tickets/') => [?created],
            ('GET', 'users/me') => {'id': 'user-1'},
            ('POST', 'support/support-tickets/') => created = {
              ...(request.data as WorkspaceRow),
              'id': 'ticket-1',
              'status': 'open',
            },
            ('GET', 'support/support-tickets/ticket-1/replies') => [
              {'author_name': 'Support', 'message': 'We’re looking into this.'},
            ],
            _ => throw StateError('Unexpected endpoint ${request.path}'),
          };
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
          theme: AppTheme.light,
          home: WorkspaceSupport(onBookRide: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No Ticket Yet'), findsOneWidget);
    await tester.tap(find.text('Create Ticket').first);
    await tester.pumpAndSettle();
    expect(find.text('Create Support Ticket'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wallet & Payments').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Summarize the issue'),
      'Deposit pending',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Tell us what happened'),
      'My deposit is pending.',
    );
    final submit = find.text('Submit Support Ticket');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(created?['user_id'], 'user-1');
    expect(
      created?['description'],
      'Category: Wallet & Payments\n\nMy deposit is pending.',
    );
    expect(find.text('All Tickets (1)'), findsOneWidget);
    final resolved = find.widgetWithText(ChoiceChip, 'Resolved');
    await tester.ensureVisible(resolved);
    await tester.pumpAndSettle();
    await tester.tap(resolved);
    await tester.pumpAndSettle();
    expect(find.text('No tickets in this view'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deposit pending'));
    await tester.pumpAndSettle();
    expect(find.text('We’re looking into this.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
