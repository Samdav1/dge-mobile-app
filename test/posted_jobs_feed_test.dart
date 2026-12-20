import 'package:dge_app/features/auth/domain/entities/auth_session.dart';
import 'package:dge_app/features/auth/domain/repositories/auth_repository.dart';
import 'package:dge_app/features/auth/presentation/auth_controller.dart';
import 'package:dge_app/features/ecosystem/domain/ecosystem_repository.dart';
import 'package:dge_app/features/ecosystem/presentation/ecosystem_providers.dart';
import 'package:dge_app/features/ecosystem/presentation/job_card.dart';
import 'package:dge_app/features/ecosystem/presentation/marketplace_pages.dart';
import 'package:dge_app/features/ecosystem/presentation/service_category_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _Auth extends Mock implements AuthRepository;

class _Catalog extends Mock implements EcosystemRepository;

void main() {
  testWidgets(
    'builds a large job feed lazily and reverses it without refetching',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final auth = _Auth();
      final catalog = _Catalog();
      when(() => catalog.categories('access')).thenAnswer(
        (_) async => const [
          ServiceCategory(id: 'cleaning', name: 'Cleaning'),
          ServiceCategory(id: 'catering', name: 'Catering'),
        ],
      );
      final session = AuthSession(
        accessToken: 'access',
        refreshToken: 'refresh',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      when(auth.getCurrentSession).thenAnswer((_) async => session);
      const query = (
        search: '',
        country: '',
        state: '',
        city: '',
        categoryId: null,
        mine: false,
        nearMe: false,
      );

      PostedJob job(int number, {String? title}) => (
        id: 'job-$number',
        createdAt: DateTime.utc(2026, 1, 1).add(Duration(minutes: number)),
        poster: 'Provider',
        image: null,
        bidCount: 0,
        paymentMethod: 'wallet',
        title: title ?? 'Listing $number',
        description: 'A job description',
        status: 'open',
        category: 'Services',
        minCents: 20000,
        maxCents: 50000,
      );

      when(() => catalog.jobs('access', query)).thenAnswer(
        (_) async => [
          for (var i = 0; i < 150; i++) job(i),
          job(149, title: 'Duplicate listing'),
        ],
      );
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          ecosystemRepositoryProvider.overrideWithValue(catalog),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restore();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: JobBoard())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Listing 149'), findsOneWidget);
      expect(find.text('Duplicate listing'), findsNothing);
      expect(find.byType(JobCardSurface).evaluate().length, lessThan(12));
      expect(find.text('Listing 0'), findsNothing);

      await tester.tap(find.text('Most recent'));
      await tester.pumpAndSettle();
      expect(find.text('Listing 0'), findsOneWidget);
      expect(find.text('Listing 149'), findsNothing);

      await tester.tap(find.text('Filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All categories'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(ServiceCategoryPicker),
          matching: find.byType(TextField),
        ),
        'cat',
      );
      await tester.pumpAndSettle();
      expect(find.text('Cleaning'), findsNothing);
      await tester.tap(find.text('Catering'));
      await tester.pumpAndSettle();
      expect(find.text('Catering'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear category filter'));
      await tester.pumpAndSettle();
      expect(find.text('All categories'), findsOneWidget);
      verify(() => catalog.jobs('access', query)).called(1);
    },
  );
}
