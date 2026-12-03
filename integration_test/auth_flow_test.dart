import 'package:dge_app/app/dge_app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('authentication screens can be reached', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: DgeApp()));

    expect(find.text('Login Account'), findsOneWidget);
    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();
    expect(find.text('Username'), findsOneWidget);
  });
}
