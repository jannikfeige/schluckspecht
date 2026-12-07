import 'package:cupertino_ui/cupertino_ui.dart';

/// Farben nach Apples Systempalette. Alle passen sich Hell/Dunkel und
/// „Kontrast erhöhen“ an; vor dem Malen mit [resolve] auflösen.
abstract final class AppColors {
  /// Akzent: Bernstein wie ein Pils im Gegenlicht.
  static const accent = CupertinoColors.systemOrange;

  /// Auf Kurs.
  static const onTarget = CupertinoColors.systemGreen;

  /// Norden auf der Kompassrose.
  static const north = CupertinoColors.systemRed;

  static const warning = CupertinoColors.systemOrange;
  static const label = CupertinoColors.label;
  static const secondaryLabel = CupertinoColors.secondaryLabel;
  static const tertiaryLabel = CupertinoColors.tertiaryLabel;
  static const separator = CupertinoColors.separator;
  static const background = CupertinoColors.systemBackground;
  static const groupedBackground = CupertinoColors.systemGroupedBackground;
  static const card = CupertinoColors.secondarySystemBackground;
  static const fill = CupertinoColors.tertiarySystemFill;

  static Color resolve(Color color, BuildContext context) =>
      CupertinoDynamicColor.resolve(color, context);
}

/// iOS-Textstile (Standardgröße „Groß“ aus den Human Interface Guidelines).
abstract final class AppText {
  static const largeTitle = TextStyle(
    fontSize: 34,
    height: 41 / 34,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.4,
  );
  static const title2 = TextStyle(
    fontSize: 22,
    height: 28 / 22,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.26,
  );
  static const headline = TextStyle(
    fontSize: 17,
    height: 22 / 17,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.43,
  );
  static const body = TextStyle(fontSize: 17, height: 22 / 17, letterSpacing: -0.43);
  static const subheadline = TextStyle(fontSize: 15, height: 20 / 15, letterSpacing: -0.23);
  static const footnote = TextStyle(fontSize: 13, height: 18 / 13, letterSpacing: -0.08);
  static const caption = TextStyle(fontSize: 12, height: 16 / 12);
}

const List<FontFeature> tabularFigures = [FontFeature.tabularFigures()];

/// Kontinuierliche Ecken wie bei iOS.
RoundedSuperellipseBorder continuousCorners(double radius) =>
    RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(radius)));

CupertinoThemeData buildTheme() => const CupertinoThemeData(
  primaryColor: AppColors.accent,
  scaffoldBackgroundColor: AppColors.background,
);
