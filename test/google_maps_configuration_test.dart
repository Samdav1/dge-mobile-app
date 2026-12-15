import 'package:dge_app/features/workspace/data/google_ride_maps.dart';
import 'package:dge_app/features/workspace/presentation/ride_map.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Android selects the map SDK and search using native build settings',
    () async {
      const channel = MethodChannel('dge.app/mobile');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var hasLocalConfig = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'androidMapsConfiguration');
        return {
          'mapEnabled': hasLocalConfig,
          'ridesKey': hasLocalConfig ? 'local-test-key' : '',
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await initializeGoogleRideMaps();
      expect(googleRideMapEnabled, isTrue);
      expect(googleRideServicesConfigured, isTrue);
      expect(RideMap.configured, isTrue);

      hasLocalConfig = false;
      await initializeGoogleRideMaps();
      expect(googleRideMapEnabled, isFalse);
      expect(googleRideServicesConfigured, isFalse);
      expect(RideMap.configured, isFalse);
    },
  );
}
