import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../compass_controller.dart';
import '../geo.dart';
import '../services/ranking.dart';
import '../services/sources.dart';
import '../shops/shop_reports_api.dart';
import '../shops/shop_sheet.dart';
import '../theme.dart';
import 'compass_dial.dart';
import 'widgets.dart';

/// Der Hauptbildschirm: Kompass, Entfernung, versteckter Name, Werte.
class CompassScreen extends StatefulWidget {
  const CompassScreen({super.key, required this.controller, this.reports});

  final CompassController controller;

  /// Für die Laden-Details mit Community-Sortiment; ohne: kein Details-Knopf.
  final ShopReportsApi? reports;

  @override
  State<CompassScreen> createState() => _CompassScreenState();
}

class _CompassScreenState extends State<CompassScreen> {
  late final AppLifecycleListener _lifecycle;
  bool _onTarget = false;

  /// Ab dieser Abweichung gilt man als „auf Kurs“, ab [_offTargetDegrees] nicht mehr.
  static const double _onTargetDegrees = 10;
  static const double _offTargetDegrees = 16;

  CompassController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.addListener(_trackOnTarget);
    _lifecycle = AppLifecycleListener(onPause: _c.pause, onResume: () => _c.resume());
    _c.start();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _c.removeListener(_trackOnTarget);
    super.dispose();
  }

  /// Merkt sich mit Hysterese, ob das Handy aufs Ziel zeigt, und vibriert beim Treffer.
  void _trackOnTarget() {
    final relative = _c.relativeBearing;
    final target = _c.target;
    final usable =
        relative != null &&
        target != null &&
        _c.heading != null &&
        _c.compassAvailable &&
        !_c.searchingWithoutTarget;
    if (!usable) {
      _onTarget = false;
      return;
    }
    final error = relative.abs();
    if (!_onTarget && error < _onTargetDegrees) {
      _onTarget = true;
      HapticFeedback.mediumImpact();
    } else if (_onTarget && error > _offTargetDegrees) {
      _onTarget = false;
    }
  }

  Future<void> _chooseCategory() async {
    final chosen = await showCategorySheet(context, _c);
    if (chosen != null) await _c.setCategory(chosen);
  }

  Future<void> _openMaps(RankedPlace target) async {
    final lat = target.place.lat.toStringAsFixed(6);
    final lon = target.place.lon.toStringAsFixed(6);
    final uri = defaultTargetPlatform == TargetPlatform.iOS
        ? Uri.https('maps.apple.com', '/', {'daddr': '$lat,$lon', 'dirflg': 'w'})
        : Uri.https('www.google.com', '/maps/dir/', {
            'api': '1',
            'destination': '$lat,$lon',
            'travelmode': 'walking',
          });
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      await showCupertinoDialog<void>(
        context: context,
        builder: (context) => CupertinoAlertDialog(
          title: const Text('Karten-App nicht verfügbar'),
          content: const Text('Die Route ließ sich nicht öffnen.'),
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _openOsmCopyright() async {
    try {
      await launchUrl(
        Uri.https('www.openstreetmap.org', '/copyright'),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
  }

  void _toggleUnit() {
    HapticFeedback.selectionClick();
    _c.toggleUnit();
  }

  @override
  Widget build(BuildContext context) {
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final background = AppColors.resolve(AppColors.background, context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: const Color(0x00000000),
        systemNavigationBarColor: background,
      ),
      child: CupertinoPageScaffold(
        backgroundColor: background,
        child: SafeArea(
          child: ListenableBuilder(
            listenable: _c,
            builder: (context, _) {
              final granted =
                  _c.locationStatus == LocationStatus.granted || _c.locationStatus == null;
              return LayoutBuilder(
                builder: (context, constraints) {
                  // Kleine Displays (iPhone SE) oder große Schrift: alles außer dem
                  // Kompass rückt zusammen.
                  final compact = constraints.maxHeight < 620;
                  return Column(
                    children: [
                      _Header(
                        emoji: _c.category.emoji,
                        label: _c.category.shortLabel,
                        compact: compact,
                        onTap: _chooseCategory,
                      ),
                      Expanded(
                        child: granted
                            ? _buildCompassColumn(context, compact: compact)
                            : PermissionPanel(controller: _c),
                      ),
                      _Footer(onTapOsm: _openOsmCopyright, compact: compact),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildCompassColumn(BuildContext context, {required bool compact}) {
    final heading = _c.heading?.heading;
    final target = _c.target;
    // Eine Hintergrund-Aktualisierung lässt das bekannte Ziel stehen.
    final searching = _c.searchingWithoutTarget;
    final status = _statusText();
    final bearing = searching ? null : target?.bearing;
    String degrees(double? value) => value == null
        ? '–'
        : '${normalizeDegrees(value.roundToDouble()).round()}° ${cardinal(value)}';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          _StatusLine(status: status),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragEnd: (details) {
                final velocity = details.primaryVelocity ?? 0;
                if (velocity.abs() < 300) return;
                HapticFeedback.selectionClick();
                _c.cycleCategory(velocity < 0 ? 1 : -1);
              },
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Kompass und Entfernung bilden eine Gruppe, eher oben: Wächst die Karte
                  // darunter, rückt der Kompass nur ein Stück statt zu springen.
                  final distanceHeight = compact ? 54.0 : 72.0;
                  final side = math.max(
                    0.0,
                    math.min(constraints.maxWidth, constraints.maxHeight - distanceHeight) - 4,
                  );
                  return Align(
                    alignment: const Alignment(0, -0.35),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox.square(
                          dimension: side,
                          child: CompassDial(
                            heading: _c.compassAvailable ? (heading ?? 0) : 0,
                            bearing: bearing,
                            onTarget: _onTarget,
                            searching: searching,
                          ),
                        ),
                        SizedBox(
                          height: distanceHeight,
                          child: Center(
                            child: DistanceDisplay(
                              distance: searching ? null : target?.distance,
                              unit: _c.unit,
                              compact: compact,
                              onTap: _toggleUnit,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          SizedBox(height: compact ? 8 : 14),
          TargetCard(
            controller: _c,
            onOpenMaps: _openMaps,
            onDetails: widget.reports == null
                ? null
                : (target) => showShopSheet(
                    context,
                    place: target.place,
                    reports: widget.reports!,
                    distance: target.distance,
                    unit: _c.unit,
                  ),
            onChangeCategory: _chooseCategory,
            headingText: _c.compassAvailable ? degrees(heading) : 'kein Kompass',
            bearingText: degrees(bearing),
            onTarget: _onTarget,
          ),
          SizedBox(height: compact ? 8 : 12),
        ],
      ),
    );
  }

  /// Text, Ton und Aktion der Statuszeile.
  _Status _statusText() {
    final c = _c;
    if (c.locationStatus == null) return const _Status('Standort wird geprüft …', busy: true);
    if (c.position == null) return const _Status('Warte auf GPS …', busy: true);
    final target = c.target;
    if (target == null) {
      if (c.phase == SearchPhase.searching) {
        return _Status('Suche nach ${c.category.searchLabel} …', busy: true);
      }
      if (c.phase == SearchPhase.error) {
        // Der Knopf „Erneut suchen“ sitzt in der Karte darunter.
        return _Status(c.errorMessage ?? 'Suche fehlgeschlagen.', tone: _Tone.warning);
      }
      if (c.nothingFound) {
        final radius = formatDistance(c.result?.radius.toDouble() ?? 50000, c.unit);
        return _Status('Nichts im Umkreis von $radius', tone: _Tone.warning);
      }
      return const _Status('Gleich geht’s los …', busy: true);
    }
    // Ab hier gibt es ein Ziel; eine laufende Aktualisierung zeigt nur den Kreisel.
    final busy = c.refreshing;
    if (c.approximateLocation) {
      return _Status(
        'Nur ungefährer Standort. Hier tippen und „Genauer Standort“ einschalten.',
        tone: _Tone.warning,
        icon: CupertinoIcons.exclamationmark_triangle_fill,
        busy: busy,
        onTap: c.fixApproximateLocation,
      );
    }
    if (!c.compassAvailable) {
      return _Status(
        'Kein Kompass: Die Nadel zeigt relativ zu Norden.',
        tone: _Tone.warning,
        busy: busy,
      );
    }
    if (c.heading == null) return const _Status('Warte auf Kompass …', busy: true);
    if (c.needsCalibration) {
      return _Status(
        'Kompass ungenau. Handy in einer liegenden 8 schwenken.',
        tone: _Tone.warning,
        icon: CupertinoIcons.exclamationmark_triangle_fill,
        busy: busy,
      );
    }
    if (_onTarget) {
      return _Status(
        'Geradeaus. Prost!',
        tone: _Tone.success,
        icon: CupertinoIcons.checkmark_circle_fill,
        busy: busy,
      );
    }
    final relative = c.relativeBearing ?? 0;
    if (relative.abs() > 135) {
      return _Status(
        'Umdrehen, es liegt hinter dir',
        tone: _Tone.normal,
        icon: CupertinoIcons.arrow_uturn_down,
        busy: busy,
      );
    }
    return relative > 0
        ? _Status(
            'Nach rechts drehen',
            tone: _Tone.normal,
            icon: CupertinoIcons.arrow_turn_up_right,
            busy: busy,
          )
        : _Status(
            'Nach links drehen',
            tone: _Tone.normal,
            icon: CupertinoIcons.arrow_turn_up_left,
            busy: busy,
          );
  }
}

enum _Tone { normal, muted, warning, success }

class _Status {
  const _Status(this.text, {this.tone = _Tone.muted, this.busy = false, this.icon, this.onTap});

  final String text;
  final _Tone tone;
  final bool busy;
  final IconData? icon;
  final VoidCallback? onTap;
}

class _Header extends StatelessWidget {
  const _Header({
    required this.emoji,
    required this.label,
    required this.compact,
    required this.onTap,
  });

  final String emoji;
  final String label;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pill = Semantics(
      label: 'Kategorie: $label. Ändern',
      button: true,
      excludeSemantics: true,
      child: CupertinoButton.tinted(
        sizeStyle: CupertinoButtonSize.small,
        onPressed: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(emoji, style: const TextStyle(fontSize: 14)),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 3),
            const Icon(CupertinoIcons.chevron_down, size: 13),
          ],
        ),
      ),
    );
    final title = Semantics(
      header: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          'Schluckspecht',
          maxLines: 1,
          style: compact ? AppText.title2 : AppText.largeTitle,
        ),
      ),
    );
    if (compact) {
      // Kleine Displays: Titel und Knopf in einer Zeile, damit der Kompass Platz hat.
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 12, 2),
        child: Row(
          children: [
            Flexible(child: title),
            const SizedBox(width: 12),
            Expanded(
              child: Align(alignment: Alignment.centerRight, child: pill),
            ),
          ],
        ),
      );
    }
    // Wie die iOS-Navigationsleiste der anderen Reiter: Knopf oben rechts,
    // großer Titel darunter.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 12, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 44,
            child: Align(alignment: Alignment.centerRight, child: pill),
          ),
          title,
        ],
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.status});

  final _Status status;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.resolve(switch (status.tone) {
      _Tone.normal => AppColors.label,
      _Tone.muted => AppColors.secondaryLabel,
      _Tone.warning => AppColors.warning,
      _Tone.success => AppColors.onTarget,
    }, context);
    final line = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 28),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (status.busy) ...[
            const CupertinoActivityIndicator(radius: 8),
            const SizedBox(width: 8),
          ],
          if (status.icon != null) ...[
            Icon(status.icon, size: 17, color: color),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              status.text,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: AppText.subheadline.copyWith(
                color: color,
                fontWeight: status.tone == _Tone.normal || status.tone == _Tone.success
                    ? FontWeight.w600
                    : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
    return Semantics(
      liveRegion: true,
      button: status.onTap != null,
      child: status.onTap == null
          ? line
          : GestureDetector(behavior: HitTestBehavior.opaque, onTap: status.onTap, child: line),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.onTapOsm, required this.compact});

  final VoidCallback onTapOsm;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTapOsm,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, compact ? 2 : 4, 16, compact ? 2 : 6),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            'Kartendaten von OpenStreetMap. Trink verantwortungsvoll.',
            textAlign: TextAlign.center,
            maxLines: 1,
            style: AppText.caption.copyWith(
              color: AppColors.resolve(AppColors.tertiaryLabel, context),
            ),
          ),
        ),
      ),
    );
  }
}
