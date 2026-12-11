import 'package:cupertino_ui/cupertino_ui.dart';

/// Farben nach Apples Systempalette. Alle passen sich Hell/Dunkel und
/// „Kontrast erhöhen“ an; vor dem Malen mit [resolve] auflösen.
///
/// Regel für die ganze App: drei Signalfarben, sonst nur System-Grautöne.
/// - [accent] (Bernstein): alles Antippbare, Hervorhebungen, und „Achtung“.
/// - [good] (Grün): auf Kurs, Promille im grünen Bereich.
/// - [danger] (Rot): über dem Limit, Löschen, Notruf, Norden.
/// Ausnahmen sind Inhalte, keine Oberfläche: Getränke-Gläser, Freundesfarben in der
/// Party, der blaue „Du bist hier“-Punkt auf der Karte (iOS-Konvention).
abstract final class AppColors {
  /// Bernstein wie ein Pils im Gegenlicht.
  static const accent = CupertinoColors.systemOrange;
  static const good = CupertinoColors.systemGreen;
  static const danger = CupertinoColors.systemRed;

  /// „Achtung“ ist bewusst die Akzentfarbe: gleiche Familie, keine vierte Farbe.
  static const warning = accent;
  static const onTarget = good;
  static const north = danger;

  static const label = CupertinoColors.label;
  static const secondaryLabel = CupertinoColors.secondaryLabel;
  static const tertiaryLabel = CupertinoColors.tertiaryLabel;
  static const separator = CupertinoColors.separator;

  /// Ein Hintergrund für alle Reiter und Sheets, darauf Karten.
  static const background = CupertinoColors.systemGroupedBackground;
  static const groupedBackground = CupertinoColors.systemGroupedBackground;
  static const card = CupertinoColors.secondarySystemGroupedBackground;
  static const fill = CupertinoColors.tertiarySystemFill;

  /// Eckenradius aller Karten.
  static const double cardRadius = 12;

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

/// Große Zahlen (Entfernung, Promille): überall gleich, dünn wie in Apples Kompass.
TextStyle numeralStyle(double size, Color color) => TextStyle(
  fontSize: size,
  height: 1.05,
  fontWeight: FontWeight.w300,
  letterSpacing: -size * 0.02,
  color: color,
  fontFeatures: tabularFigures,
);

/// Kontinuierliche Ecken wie bei iOS.
RoundedSuperellipseBorder continuousCorners(double radius) =>
    RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(radius)));

CupertinoThemeData buildTheme() => const CupertinoThemeData(
  primaryColor: AppColors.accent,
  scaffoldBackgroundColor: AppColors.background,
);
