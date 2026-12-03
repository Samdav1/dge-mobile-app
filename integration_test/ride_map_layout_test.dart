import 'package:dge_app/app/theme/app_theme.dart';
import 'package:dge_app/features/workspace/presentation/ride_booking.dart';
import 'package:dge_app/features/workspace/presentation/ride_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('configured booking map accepts both pins in $mode', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: mode,
            home: const Scaffold(body: RideBooking()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final map = find.byType(RideMap);
      expect(map, findsOneWidget);
      final center = tester.getCenter(map);
      await tester.tapAt(center - const Offset(25, 20));
      await tester.pumpAndSettle();
      await tester.tapAt(center + const Offset(25, 20));
      await tester.pumpAndSettle();
      expect(tester.widget<RideMap>(map).pickup, isNotNull);
      expect(tester.widget<RideMap>(map).destination, isNotNull);
      expect(tester.takeException(), isNull);
    }, skip: !RideMap.configured);
  }
}
