import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../compass_controller.dart';
import '../geo.dart';
import '../models/category.dart';
import '../services/ranking.dart';
import '../services/sources.dart';
import '../theme.dart';

/// Große Entfernungsanzeige: „126 m“.
class DistanceDisplay extends StatelessWidget {
  const DistanceDisplay({super.key, required this.distance, required this.unit});

  final double? distance;
  final DistanceUnit unit;

  @override
  Widget build(BuildContext context) {
    final formatted = distance == null ? null : formatDistance(distance!, unit);
    return Semantics(
      label: formatted == null
          ? 'Entfernung unbekannt'
          : 'Entfernung ${formatted.value} ${formatted.unit}',
      excludeSemantics: true,
      // Schon 60 pt groß: Systemschriftgröße nicht noch obendrauf, sonst
      // drückt die Zahl den Kompass auf kleinen Displays zusammen.
      child: MediaQuery.withNoTextScaling(child: _distanceRow(formatted)),
    );
  }

  Widget _distanceRow(FormattedDistance? formatted) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          formatted?.value ?? '–',
          style: TextStyle(
            fontSize: 60,
            height: 1.05,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.5,
            color: formatted == null ? AppColors.faint : AppColors.text,
            fontFeatures: tabularFigures,
          ),
        ),
        if (formatted != null) ...[
          const SizedBox(width: 6),
          Text(
            formatted.unit,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: AppColors.muted,
            ),
          ),
        ],
      ],
    );
  }
}

/// Der geschwärzte Balken, der den Namen des Ziels versteckt – bis man tippt.
class RevealCard extends StatelessWidget {
  const RevealCard({
    super.key,
    required this.controller,
    required this.onOpenMaps,
    required this.onChangeCategory,
  });

  final CompassController controller;
  final void Function(RankedPlace target) onOpenMaps;
  final VoidCallback onChangeCategory;

  @override
  Widget build(BuildContext context) {
    final target = controller.target;
    final Widget child;
    if (target == null) {
      child = _placeholder();
    } else if (!controller.revealed) {
      child = _CensorBar(
        key: const ValueKey('censor'),
        onTap: () {
          HapticFeedback.mediumImpact();
          controller.reveal();
        },
      );
    } else {
      child = _RevealedInfo(
        key: const ValueKey('revealed'),
        target: target,
        index: controller.selectedIndex,
        count: controller.targetCount,
        onOpenMaps: () => onOpenMaps(target),
        onNext: controller.targetCount > 1
            ? () {
                HapticFeedback.selectionClick();
                controller.nextTarget();
              }
            : null,
        onHide: controller.hide,
      );
    }
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(duration: const Duration(milliseconds: 220), child: child),
    );
  }

  Widget _placeholder() {
    if (controller.phase == SearchPhase.error) {
      return Center(
        key: const ValueKey('error'),
        child: FilledButton.icon(
          onPressed: controller.retry,
          icon: const Icon(Icons.refresh),
          label: const Text('Nochmal versuchen'),
        ),
      );
    }
    if (controller.nothingFound) {
      return Center(
        key: const ValueKey('nothing'),
        child: OutlinedButton.icon(
          onPressed: onChangeCategory,
          icon: const Icon(Icons.swap_horiz),
          label: const Text('Andere Kategorie'),
        ),
      );
    }
    return const _CensorBar(key: ValueKey('loading'), label: 'SUCHE LÄUFT …');
  }
}

class _CensorBar extends StatelessWidget {
  const _CensorBar({super.key, this.onTap, this.label = 'TIPPEN ZUM AUFDECKEN'});

  final VoidCallback? onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: onTap != null ? 'Ziel aufdecken' : label,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 26,
                  width: double.infinity,
                  child: CustomPaint(painter: _StripePainter(active: onTap != null)),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  letterSpacing: 2.4,
                  fontWeight: FontWeight.w700,
                  color: AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StripePainter extends CustomPainter {
  const _StripePainter({required this.active});

  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.surfaceHigh);
    final stripe = Paint()
      ..color = active ? const Color(0xFF34343E) : const Color(0xFF26262D)
      ..strokeWidth = 7;
    for (double x = -size.height; x < size.width + size.height; x += 16) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), stripe);
    }
  }

  @override
  bool shouldRepaint(_StripePainter oldDelegate) => oldDelegate.active != active;
}

class _RevealedInfo extends StatelessWidget {
  const _RevealedInfo({
    super.key,
    required this.target,
    required this.index,
    required this.count,
    required this.onOpenMaps,
    required this.onNext,
    required this.onHide,
  });

  final RankedPlace target;
  final int index;
  final int count;
  final VoidCallback onOpenMaps;
  final VoidCallback? onNext;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    final place = target.place;
    final details = [place.kindLabel, ?place.address].join(' · ');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      place.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      details,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                    if (place.openingHours != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        '🕒 ${place.openingHours}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Wieder verstecken',
                onPressed: onHide,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.visibility_off_outlined, size: 20, color: AppColors.faint),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onOpenMaps,
                    icon: const Icon(Icons.directions_walk, size: 20),
                    label: const Text('Route'),
                  ),
                ),
                if (onNext != null) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onNext,
                      child: Text(
                        'Nächster  ${index + 1}/$count',
                        style: const TextStyle(fontFeatures: tabularFigures),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Kachel mit Überschrift und Wert, z. B. „KURS 123°“.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.onTap,
    this.highlight = false,
  });

  final String label;
  final String value;
  final VoidCallback? onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          child: Column(
            children: [
              Text(
                label,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 10,
                  letterSpacing: 1.6,
                  fontWeight: FontWeight.w700,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: highlight ? AppColors.gold : AppColors.text,
                    fontFeatures: tabularFigures,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Zeigt die Kategorien zur Auswahl. Gibt die gewählte zurück.
Future<PlaceCategory?> showCategorySheet(BuildContext context, PlaceCategory current) {
  return showModalBottomSheet<PlaceCategory>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) {
      final maxHeight = MediaQuery.sizeOf(context).height * 0.85;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                'Wohin soll die Nadel zeigen?',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
            for (final category in kCategories)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                leading: Text(category.emoji, style: const TextStyle(fontSize: 26)),
                title: Text(category.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                  category.description,
                  style: const TextStyle(color: AppColors.muted),
                ),
                trailing: category.id == current.id
                    ? const Icon(Icons.check_circle, color: AppColors.accent)
                    : null,
                selected: category.id == current.id,
                onTap: () => Navigator.of(context).pop(category),
              ),
          ],
        ),
      );
    },
  );
}

/// Erklärt, warum der Standort gebraucht wird, und hilft beim Freigeben.
class PermissionPanel extends StatelessWidget {
  const PermissionPanel({super.key, required this.controller});

  final CompassController controller;

  @override
  Widget build(BuildContext context) {
    final status = controller.locationStatus;
    final (String title, String text, String action, VoidCallback onAction) = switch (status) {
      LocationStatus.serviceDisabled => (
        'Ortung ist aus',
        'Schalte die Ortungsdienste ein, damit der Specht weiß, wo du stehst.',
        'Einstellungen öffnen',
        controller.openLocationSettings,
      ),
      LocationStatus.deniedForever => (
        'Standort gesperrt',
        'Du hast den Standortzugriff abgelehnt. Erlaube ihn in den Einstellungen '
            '(„Beim Verwenden der App“), sonst weiß die Nadel nicht, wohin.',
        'Einstellungen öffnen',
        controller.openAppSettings,
      ),
      _ => (
        'Wo bist du?',
        'Ohne Standort keine Peilung. Deine Position geht nur für die Umkreissuche '
            'an OpenStreetMap und wird nirgends gespeichert.',
        'Standort erlauben',
        controller.requestLocation,
      ),
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('📍', style: TextStyle(fontSize: 56)),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, height: 1.4, color: AppColors.muted),
            ),
            const SizedBox(height: 24),
            FilledButton(onPressed: onAction, child: Text(action)),
            if (status != LocationStatus.denied) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: controller.requestLocation,
                child: const Text('Nochmal prüfen'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Einfache Pulsanimation für „Suche GPS“.
class PulsingDot extends StatefulWidget {
  const PulsingDot({super.key, this.color = AppColors.accent});

  final Color color;

  @override
  State<PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<PulsingDot> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        return Opacity(
          opacity: 0.35 + 0.65 * (0.5 + 0.5 * math.cos(t * 2 * math.pi)),
          child: Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
          ),
        );
      },
    );
  }
}
