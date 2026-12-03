import 'package:material_ui/material_ui.dart';

import '../../core/widgets/dge_app_bar.dart';

abstract final class AppTheme {
  static ThemeData get light {
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: dgeGold,
        primary: dgeGold,
        onPrimary: Colors.white,
      ),
      scaffoldBackgroundColor: const Color(0xFF10162A),
      fontFamily: null,
    );
  }

  static ThemeData get dark {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: dgeGold,
        primary: dgeGold,
        onPrimary: const Color(0xFF19160E),
        brightness: Brightness.dark,
      ),
    );
  }
}
