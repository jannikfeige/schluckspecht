import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';

/// Liquid Glass für Flutter, nach dem iOS-26/27-Vorbild (HIG „Materials“).
///
/// Nur für die schwebende Bedienebene: Tab-Leiste, Knöpfe in der Navigationsleiste,
/// Sheets, Bedienelemente über der Karte. Inhalte (Karten, Listen, Kompass) bleiben deckend.
/// Werte aus der Flutter-Übersetzung der HIG-Anleitung: Unschärfe 20–40 px (regular) bzw.
/// 8–16 px (clear), Füllung 60–80 % bzw. 20–40 %, Sättigung ×1,2–1,5, feine helle Kante.
/// Bei „Kontrast erhöhen“ wird das Glas deckend.
enum GlassVariant { regular, clear }

/// Sättigung leicht anheben, damit Farben hinter dem Glas lebendig bleiben.
ColorFilter _saturation(double s) {
  const r = 0.2126, g = 0.7152, b = 0.0722;
  final i = 1 - s;
  return ColorFilter.matrix(<double>[
    r * i + s, g * i, b * i, 0, 0, //
    r * i, g * i + s, b * i, 0, 0, //
    r * i, g * i, b * i + s, 0, 0, //
    0, 0, 0, 1, 0, //
  ]);
}

class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.shape = const StadiumBorder(),
    this.variant = GlassVariant.regular,
    this.tint,
    this.shadow = true,
  });

  final Widget child;
  final ShapeBorder shape;
  final GlassVariant variant;

  /// Farbe für eine hervorgehobene Hauptaktion (färbt den Hintergrund, nicht die Schrift).
  final Color? tint;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final opaque = MediaQuery.highContrastOf(context);
    final regular = variant == GlassVariant.regular;
    final base = dark ? const Color(0xFF2C2C2E) : const Color(0xFFFFFFFF);
    final fillAlpha = opaque ? 1.0 : (regular ? (dark ? 0.62 : 0.72) : 0.28);
    final fill = tint != null
        ? AppColors.resolve(tint!, context).withValues(alpha: opaque ? 1 : 0.92)
        : base.withValues(alpha: fillAlpha);
    final edge = opaque
        ? AppColors.resolve(AppColors.separator, context)
        : Color.fromRGBO(255, 255, 255, dark ? 0.16 : 0.6);

    final decorated = DecoratedBox(
      decoration: ShapeDecoration(
        color: fill,
        shape: shape is OutlinedBorder
            ? (shape as OutlinedBorder).copyWith(side: BorderSide(color: edge, width: 0.8))
            : shape,
      ),
      child: child,
    );

    final clipped = ClipPath(
      clipper: ShapeBorderClipper(shape: shape),
      child: opaque
          ? decorated
          : BackdropFilter(
              filter: ImageFilter.compose(
                outer: _saturation(1.35),
                inner: ImageFilter.blur(sigmaX: regular ? 28 : 12, sigmaY: regular ? 28 : 12),
              ),
              child: decorated,
            ),
    );
    if (!shadow) return clipped;
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape,
        shadows: [
          BoxShadow(
            color: Color.fromRGBO(0, 0, 0, dark ? 0.35 : 0.12),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: clipped,
    );
  }
}

/// Runder oder kapselförmiger Glas-Knopf für die Bedienebene (44 pt).
///
/// Standard: einfarbig (Beschriftung in Textfarbe). [prominent]: Akzentfarbe im
/// Hintergrund, weiße Schrift – höchstens ein bis zwei pro Ansicht (HIG „Buttons“).
class GlassButton extends StatelessWidget {
  const GlassButton({
    super.key,
    this.icon,
    this.label,
    this.leading,
    required this.onPressed,
    required this.semanticLabel,
    this.prominent = false,
    this.variant = GlassVariant.regular,
    this.trailingIcon,
  }) : assert(icon != null || label != null);

  /// Kleines Symbol hinter dem Text, z. B. ein Pfeil für ein Auswahlmenü.
  final IconData? trailingIcon;

  final IconData? icon;
  final String? label;

  /// Etwas vor dem Text, z. B. ein Emoji.
  final Widget? leading;
  final VoidCallback? onPressed;
  final String semanticLabel;
  final bool prominent;
  final GlassVariant variant;

  @override
  Widget build(BuildContext context) {
    final foreground = prominent
        ? CupertinoColors.white
        : AppColors.resolve(AppColors.label, context);
    final enabled = onPressed != null;
    final content = label == null
        ? Icon(icon, size: 20, color: foreground)
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ?leading,
              if (leading != null) const SizedBox(width: 6),
              if (icon != null) ...[
                Icon(icon, size: 17, color: foreground),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.subheadline.copyWith(
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
              ),
              if (trailingIcon != null) ...[
                const SizedBox(width: 4),
                Icon(trailingIcon, size: 13, color: foreground),
              ],
            ],
          );
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      excludeSemantics: true,
      child: _Pressable(
        onTap: onPressed,
        child: Opacity(
          opacity: enabled ? 1 : 0.4,
          child: Glass(
            shape: label == null ? const CircleBorder() : const StadiumBorder(),
            variant: variant,
            tint: prominent ? AppColors.accent : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              child: Padding(
                padding: label == null
                    ? EdgeInsets.zero
                    : const EdgeInsets.symmetric(horizontal: 16),
                child: Center(widthFactor: 1, heightFactor: 1, child: content),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Leichtes Eindrücken als Rückmeldung auf Berührung (entfällt bei „Bewegung reduzieren“).
class _Pressable extends StatefulWidget {
  const _Pressable({required this.onTap, required this.child});

  final VoidCallback? onTap;
  final Widget child;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down && !still ? 0.94 : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Hauptaktion im Inhalt (z. B. „Getränk eintragen“): Kapsel in der Akzentfarbe.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    this.icon,
    required this.onPressed,
    this.compact = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: CupertinoButton.filled(
        sizeStyle: compact ? CupertinoButtonSize.medium : CupertinoButtonSize.large,
        borderRadius: const BorderRadius.all(Radius.circular(100)),
        onPressed: onPressed,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 19), const SizedBox(width: 6)],
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
    );
  }
}

/// Nebenaktion im Inhalt: graue Kapsel mit Text in Textfarbe (einfarbig, HIG „Color on glass“).
class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.label,
    this.icon,
    required this.onPressed,
    this.compact = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.resolve(AppColors.label, context);
    return SizedBox(
      width: double.infinity,
      child: CupertinoButton(
        sizeStyle: compact ? CupertinoButtonSize.medium : CupertinoButtonSize.large,
        color: AppColors.resolve(AppColors.fill, context),
        borderRadius: const BorderRadius.all(Radius.circular(100)),
        onPressed: onPressed,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 18, color: fg), const SizedBox(width: 6)],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: fg, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Hintergrund eines Sheets: Liquid Glass (regular), darüber deckende Inhalts-Karten.
class GlassSheetSurface extends StatelessWidget {
  const GlassSheetSurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const Glass(shape: RoundedRectangleBorder(), shadow: false, child: SizedBox.expand()),
        child,
      ],
    );
  }
}

/// Kopf eines Sheets wie in iOS 26/27: links ✕ (Abbrechen), Mitte Titel, rechts ✓ als
/// hervorgehobene Hauptaktion – oder nur ✕ zum Schließen (HIG „Sheets“).
class GlassSheetBar extends StatelessWidget implements ObstructingPreferredSizeWidget {
  const GlassSheetBar({
    super.key,
    required this.title,
    this.onCancel,
    this.actionLabel,
    this.onAction,
    this.onClose,
  });

  final String title;
  final VoidCallback? onCancel;

  /// Name der Hauptaktion für Screenreader, z. B. „Hinzufügen“.
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Nur Schließen (rechts ✕), für Sheets ohne Bestätigung.
  final VoidCallback? onClose;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  bool shouldFullyObstruct(BuildContext context) => true;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: onCancel == null
                  ? null
                  : GlassButton(
                      icon: CupertinoIcons.xmark,
                      semanticLabel: 'Abbrechen',
                      onPressed: onCancel,
                    ),
            ),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.headline,
                ),
              ),
            ),
            SizedBox(
              width: 44,
              child: onClose != null
                  ? GlassButton(
                      icon: CupertinoIcons.xmark,
                      semanticLabel: 'Schließen',
                      onPressed: onClose,
                    )
                  : actionLabel == null
                  ? null
                  : GlassButton(
                      icon: CupertinoIcons.checkmark,
                      semanticLabel: actionLabel!,
                      prominent: true,
                      onPressed: onAction,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
