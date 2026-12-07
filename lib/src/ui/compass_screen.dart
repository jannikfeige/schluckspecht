import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../compass_controller.dart';
import '../geo.dart';
import '../services/ranking.dart';
import '../services/sources.dart';
import '../theme.dart';
import 'compass_dial.dart';
import 'widgets.dart';

/// Der Hauptbildschirm: Kompass, Entfernung, versteckter Name, Werte.
class CompassScreen extends StatefulWidget {
  const CompassScreen({super.key, required this.controller});

  final CompassController controller;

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
    final chosen = await showCategorySheet(context, _c.category);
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
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Karten-App ließ sich nicht öffnen.')));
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _c,
          builder: (context, _) {
            final granted =
                _c.locationStatus == LocationStatus.granted || _c.locationStatus == null;
            return Column(
              children: [
                _Header(
                  emoji: _c.category.emoji,
                  label: _c.category.shortLabel,
                  onTap: _chooseCategory,
                ),
                Expanded(child: granted ? _buildCompass(context) : PermissionPanel(controller: _c)),
                _Footer(onTapOsm: _openOsmCopyright),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildCompass(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) =>
          _buildCompassColumn(context, compact: constraints.maxHeight < 560),
    );
  }

  Widget _buildCompassColumn(BuildContext context, {required bool compact}) {
    final heading = _c.heading?.heading;
    final target = _c.target;
    // Eine Hintergrund-Aktualisierung lässt das bekannte Ziel stehen.
    final searching = _c.searchingWithoutTarget;
    final status = _statusText();
    final gap = compact ? 6.0 : 12.0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          const SizedBox(height: 4),
          _StatusLine(text: status.text, tone: status.tone, busy: status.busy, onTap: status.onTap),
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
                  final side = math.min(constraints.maxWidth, constraints.maxHeight);
                  return Center(
                    child: SizedBox.square(
                      dimension: math.max(0, side - 8),
                      child: CompassDial(
                        heading: _c.compassAvailable ? (heading ?? 0) : 0,
                        bearing: searching ? null : target?.bearing,
                        onTarget: _onTarget,
                        searching: searching,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          DistanceDisplay(distance: searching ? null : target?.distance, unit: _c.unit),
          SizedBox(height: compact ? 6 : 10),
          RevealCard(controller: _c, onOpenMaps: _openMaps, onChangeCategory: _chooseCategory),
          SizedBox(height: gap),
          _StatsRow(controller: _c, onTarget: _onTarget),
          // Auf kleinen Displays bleibt der Kompass wichtiger; Kategorie geht
          // weiterhin über den Chip oben oder per Wischen.
          if (compact)
            const SizedBox(height: 8)
          else ...[
            const SizedBox(height: 4),
            _CategorySwitcher(
              onPrevious: () => _c.cycleCategory(-1),
              onNext: () => _c.cycleCategory(1),
              onOpen: _chooseCategory,
            ),
          ],
        ],
      ),
    );
  }

  /// Text, Ton und Aktion der Statuszeile.
  _Status _statusText() {
    final c = _c;
    if (c.locationStatus == null) return const _Status('Standort wird geprüft …', busy: true);
    if (c.position == null) return const _Status('Suche GPS-Signal …', busy: true);
    final target = c.target;
    if (target == null) {
      if (c.phase == SearchPhase.searching) {
        return _Status('Suche nach ${c.category.searchLabel} …', busy: true);
      }
      if (c.phase == SearchPhase.error) {
        // „Nochmal“-Knopf sitzt in der Karte darunter.
        return _Status(c.errorMessage ?? 'Suche fehlgeschlagen.', tone: _Tone.warning);
      }
      if (c.nothingFound) {
        final radius = formatDistance(c.result?.radius.toDouble() ?? 50000, c.unit);
        return _Status('Nichts im Umkreis von $radius. Andere Kategorie?', tone: _Tone.warning);
      }
      return const _Status('Gleich geht’s los …', busy: true);
    }
    // Ab hier gibt es ein Ziel; eine laufende Aktualisierung zeigt nur den Punkt.
    final busy = c.refreshing;
    if (c.approximateLocation) {
      return _Status(
        'Nur ungefährer Standort – tippen für „Genauer Standort“',
        tone: _Tone.warning,
        busy: busy,
        onTap: c.fixApproximateLocation,
      );
    }
    if (!c.compassAvailable) {
      return _Status(
        'Kein Kompass: Nadel zeigt relativ zu Norden',
        tone: _Tone.warning,
        busy: busy,
      );
    }
    if (c.heading == null) return const _Status('Warte auf Kompass …', busy: true);
    if (c.needsCalibration) {
      return _Status(
        'Kompass ungenau – Handy in einer 8 schwenken',
        tone: _Tone.warning,
        busy: busy,
      );
    }
    if (_onTarget) return _Status('Geradeaus! Prost 🍻', tone: _Tone.success, busy: busy);
    final relative = c.relativeBearing ?? 0;
    if (relative.abs() > 135) {
      return _Status('Umdrehen – es liegt hinter dir', tone: _Tone.normal, busy: busy);
    }
    return relative > 0
        ? _Status('Nach rechts drehen  →', tone: _Tone.normal, busy: busy)
        : _Status('←  Nach links drehen', tone: _Tone.normal, busy: busy);
  }
}

class _Status {
  const _Status(this.text, {this.tone = _Tone.muted, this.busy = false, this.onTap});

  final String text;
  final _Tone tone;
  final bool busy;
  final VoidCallback? onTap;
}

enum _Tone { normal, muted, warning, success }

class _Header extends StatelessWidget {
  const _Header({required this.emoji, required this.label, required this.onTap});

  final String emoji;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 4),
      child: Row(
        children: [
          const Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                'SCHLUCKSPECHT',
                maxLines: 1,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 3.5,
                  color: AppColors.text,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: Material(
                color: AppColors.surface,
                shape: const StadiumBorder(side: BorderSide(color: AppColors.outline)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(emoji, style: const TextStyle(fontSize: 15)),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                        ),
                        const Icon(Icons.expand_more, size: 18, color: AppColors.muted),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.text, required this.tone, required this.busy, this.onTap});

  final String text;
  final _Tone tone;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = switch (tone) {
      _Tone.normal => AppColors.text,
      _Tone.muted => AppColors.muted,
      _Tone.warning => AppColors.gold,
      _Tone.success => AppColors.gold,
    };
    final line = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 24),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (busy) ...[const PulsingDot(), const SizedBox(width: 8)],
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                height: 1.25,
                fontWeight: tone == _Tone.success ? FontWeight.w800 : FontWeight.w600,
                color: color,
                decoration: onTap == null ? null : TextDecoration.underline,
                decorationColor: color.withValues(alpha: 0.5),
              ),
            ),
          ),
        ],
      ),
    );
    return Semantics(
      liveRegion: true,
      button: onTap != null,
      child: onTap == null
          ? line
          : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: line),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.controller, required this.onTarget});

  final CompassController controller;
  final bool onTarget;

  @override
  Widget build(BuildContext context) {
    final heading = controller.heading?.heading;
    final bearing = controller.searchingWithoutTarget ? null : controller.target?.bearing;
    String degrees(double? value) => value == null
        ? '–'
        : '${normalizeDegrees(value.roundToDouble()).round()}° ${cardinal(value)}';
    return Row(
      children: [
        Expanded(
          child: StatTile(
            label: 'KURS',
            value: controller.compassAvailable ? degrees(heading) : 'kein',
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: StatTile(label: 'PEILUNG', value: degrees(bearing), highlight: onTarget),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: StatTile(
            label: 'EINHEIT',
            value: controller.unit == DistanceUnit.metric ? 'METER' : 'FEET',
            onTap: () {
              HapticFeedback.selectionClick();
              controller.toggleUnit();
            },
          ),
        ),
      ],
    );
  }
}

class _CategorySwitcher extends StatelessWidget {
  const _CategorySwitcher({required this.onPrevious, required this.onNext, required this.onOpen});

  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          tooltip: 'Vorige Kategorie',
          onPressed: onPrevious,
          icon: const Icon(Icons.chevron_left, color: AppColors.muted),
        ),
        Expanded(
          child: TextButton(
            onPressed: onOpen,
            style: TextButton.styleFrom(foregroundColor: AppColors.muted),
            child: const Text(
              'KATEGORIE WECHSELN',
              style: TextStyle(fontSize: 11, letterSpacing: 2.2, fontWeight: FontWeight.w800),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Nächste Kategorie',
          onPressed: onNext,
          icon: const Icon(Icons.chevron_right, color: AppColors.muted),
        ),
      ],
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.onTapOsm});

  final VoidCallback onTapOsm;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: GestureDetector(
        onTap: onTapOsm,
        child: const Text(
          'Kartendaten © OpenStreetMap-Mitwirkende · Trink verantwortungsvoll',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 10, color: AppColors.faint),
        ),
      ),
    );
  }
}
