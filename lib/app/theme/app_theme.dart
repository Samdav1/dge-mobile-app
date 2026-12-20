import 'package:material_ui/material_ui.dart';

import '../../core/widgets/dge_app_bar.dart';

abstract final class AppTheme {
  static const _fontFamily = 'Inter';
  static const _textTheme = TextTheme(
    headlineLarge: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -.7),
    headlineMedium: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -.6),
    headlineSmall: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -.45),
    titleLarge: TextStyle(fontWeight: FontWeight.w600, letterSpacing: -.3),
    titleMedium: TextStyle(fontWeight: FontWeight.w600, letterSpacing: -.15),
    titleSmall: TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0),
    bodyLarge: TextStyle(letterSpacing: 0),
    bodyMedium: TextStyle(letterSpacing: 0),
    bodySmall: TextStyle(letterSpacing: 0),
    labelLarge: TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0),
    labelMedium: TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0),
    labelSmall: TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0),
  );

  static final _bottomSheetTheme = BottomSheetThemeData(
    backgroundColor: Colors.white,
    modalBackgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    shadowColor: dgeGold.withValues(alpha: .55),
    modalElevation: 12,
    dragHandleColor: dgeGold,
    dragHandleSize: const Size(36, 4),
  );

  static final _cardTheme = CardThemeData(
    color: Colors.white,
    surfaceTintColor: Colors.transparent,
    shadowColor: dgeGold.withValues(alpha: .45),
    elevation: 3,
  );

  static final _dialogTheme = DialogThemeData(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    shadowColor: dgeGold.withValues(alpha: .55),
    elevation: 12,
  );

  static const _chipTheme = ChipThemeData(
    secondarySelectedColor: dgeGold,
    secondaryLabelStyle: TextStyle(color: Colors.white),
    checkmarkColor: Colors.white,
  );

  static const _progressTheme = ProgressIndicatorThemeData(linearMinHeight: 1);

  static ThemeData get light {
    return ThemeData(
      useMaterial3: true,
      bottomSheetTheme: _bottomSheetTheme,
      cardTheme: _cardTheme,
      chipTheme: _chipTheme,
      dialogTheme: _dialogTheme,
      progressIndicatorTheme: _progressTheme,
      colorScheme: ColorScheme.fromSeed(
        seedColor: dgeGold,
        primary: dgeGold,
        onPrimary: Colors.white,
      ),
      scaffoldBackgroundColor: const Color(0xFF10162A),
      fontFamily: _fontFamily,
      textTheme: _textTheme,
    );
  }

  static ThemeData get dark {
    return ThemeData(
      useMaterial3: true,
      bottomSheetTheme: _bottomSheetTheme,
      cardTheme: _cardTheme.copyWith(color: const Color(0xFF242424)),
      chipTheme: _chipTheme,
      progressIndicatorTheme: _progressTheme,
      brightness: Brightness.dark,
      fontFamily: _fontFamily,
      textTheme: _textTheme,
      colorScheme: ColorScheme.fromSeed(
        seedColor: dgeGold,
        primary: dgeGold,
        onPrimary: Colors.white,
        brightness: Brightness.dark,
      ),
    );
  }
}
