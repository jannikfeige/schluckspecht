import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';
import '../tracker/tracker_controller.dart';

/// Farbe je Promille-Stufe: grün normal, Bernstein ab 70 % des Limits, rot darüber.
Color levelColor(Level level) => switch (level) {
  Level.ok => AppColors.good,
  Level.warn => AppColors.warning,
  Level.over => AppColors.danger,
};

Color resolved(BuildContext context, Color color) => AppColors.resolve(color, context);

/// Weiße bzw. dunkelgraue Karte auf gruppiertem Hintergrund.
class GroupCard extends StatelessWidget {
  const GroupCard({super.key, required this.child, this.padding = EdgeInsets.zero, this.color});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: resolved(context, color ?? AppColors.card),
        shape: continuousCorners(AppColors.cardRadius),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// Kleine Überschrift über einer Gruppe, wie in den iOS-Einstellungen.
class GroupHeader extends StatelessWidget {
  const GroupHeader(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: AppText.footnote.copyWith(color: resolved(context, AppColors.secondaryLabel)),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Fußnote unter einer Gruppe.
class GroupFooter extends StatelessWidget {
  const GroupFooter(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 7, 16, 0),
      child: Text(
        text,
        style: AppText.footnote.copyWith(color: resolved(context, AppColors.secondaryLabel)),
      ),
    );
  }
}

/// Trennlinie zwischen Zeilen einer Gruppe.
class RowDivider extends StatelessWidget {
  const RowDivider({super.key, this.indent = 16});

  final double indent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: indent),
      child: Container(height: 0.5, color: resolved(context, AppColors.separator)),
    );
  }
}

/// Eine Zeile mit farbigem Symbol, Titel, Untertitel und Pfeil (wie in „Einstellungen“).
class ActionRow extends StatelessWidget {
  const ActionRow({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return CupertinoListTile(
      leading: DecoratedBox(
        decoration: ShapeDecoration(
          color: resolved(context, iconColor),
          shape: continuousCorners(7),
        ),
        child: SizedBox.square(
          dimension: 30,
          child: Icon(icon, size: 18, color: CupertinoColors.white),
        ),
      ),
      leadingSize: 30,
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: trailing ?? (onTap == null ? null : const CupertinoListTileChevron()),
      onTap: onTap,
    );
  }
}

/// Kurze Bestätigung oben am Bildschirm, verschwindet von selbst.
void showToast(BuildContext context, String text, {bool error = false}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => _Toast(text: text, error: error, onDone: () => entry.remove()),
  );
  overlay.insert(entry);
}

class _Toast extends StatefulWidget {
  const _Toast({required this.text, required this.error, required this.onDone});

  final String text;
  final bool error;
  final VoidCallback onDone;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> {
  bool _shown = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _shown = true);
    });
    _timer = Timer(const Duration(milliseconds: 1800), () {
      if (!mounted) return;
      setState(() => _shown = false);
      _timer = Timer(const Duration(milliseconds: 300), widget.onDone);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 8;
    return Positioned(
      top: top,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Semantics(
          liveRegion: true,
          child: AnimatedOpacity(
            opacity: _shown ? 1 : 0,
            duration: const Duration(milliseconds: 220),
            child: AnimatedSlide(
              offset: _shown ? Offset.zero : const Offset(0, -0.4),
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              child: Center(
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: resolved(context, CupertinoColors.tertiarySystemBackground),
                    shape: const StadiumBorder(),
                    shadows: const [
                      BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, 6)),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          widget.error
                              ? CupertinoIcons.exclamationmark_circle_fill
                              : CupertinoIcons.checkmark_circle_fill,
                          size: 18,
                          color: resolved(
                            context,
                            widget.error ? AppColors.danger : AppColors.good,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          widget.text,
                          style: AppText.subheadline.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ja/Nein-Abfrage im iOS-Stil. Gibt `true` bei Bestätigung zurück.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  required String confirm,
  bool destructive = false,
}) async {
  final result = await showCupertinoDialog<bool>(
    context: context,
    builder: (context) => CupertinoAlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Abbrechen'),
        ),
        CupertinoDialogAction(
          isDestructiveAction: destructive,
          isDefaultAction: !destructive,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Auswahl-Chip, überall gleich: gewählt Bernstein mit weißer Schrift, sonst Grau.
/// [floating] für Chips über der Karte (mit Schatten auf Kartenhintergrund).
class AppChip extends StatelessWidget {
  const AppChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.floating = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool floating;

  @override
  Widget build(BuildContext context) {
    final accent = resolved(context, AppColors.accent);
    final idle = floating ? AppColors.card : AppColors.fill;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          constraints: const BoxConstraints(minHeight: 34),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: ShapeDecoration(
            color: selected ? accent : resolved(context, idle),
            shape: const StadiumBorder(),
            shadows: floating
                ? const [BoxShadow(color: Color(0x26000000), blurRadius: 8, offset: Offset(0, 2))]
                : null,
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: AppText.subheadline.copyWith(
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? CupertinoColors.white : resolved(context, AppColors.label),
            ),
          ),
        ),
      ),
    );
  }
}
