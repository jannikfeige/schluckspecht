import 'package:material_ui/material_ui.dart';

abstract final class AppColors {
  static const background = Color(0xFF09090B);
  static const surface = Color(0xFF131317);
  static const surfaceHigh = Color(0xFF1C1C22);
  static const outline = Color(0xFF2A2A32);
  static const accent = Color(0xFFFF4B2B);
  static const accentDeep = Color(0xFFB8250F);
  static const gold = Color(0xFFFFC23A);
  static const text = Color(0xFFF4F4F5);
  static const muted = Color(0xFF8C8C97);
  static const faint = Color(0xFF4B4B56);
}

const List<FontFeature> tabularFigures = [FontFeature.tabularFigures()];

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: AppColors.accent, brightness: Brightness.dark)
      .copyWith(
        primary: AppColors.accent,
        onPrimary: Colors.white,
        secondary: AppColors.gold,
        surface: AppColors.surface,
        onSurface: AppColors.text,
        outline: AppColors.outline,
      );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    splashFactory: InkSparkle.splashFactory,
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      dragHandleColor: AppColors.faint,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.accent,
        foregroundColor: Colors.white,
        textStyle: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.text,
        side: const BorderSide(color: AppColors.outline),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
  );
}
