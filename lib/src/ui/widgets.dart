import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../compass_controller.dart';
import '../geo.dart';
import '../models/category.dart';
import '../services/ranking.dart';
import '../services/sources.dart';
import '../theme.dart';
import 'glass.dart';

/// Die große Entfernungsanzeige. Antippen wechselt Meter/Feet.
class DistanceDisplay extends StatelessWidget {
  const DistanceDisplay({
    super.key,
    required this.distance,
    required this.unit,
    this.compact = false,
    this.onTap,
  });

  final double? distance;
  final DistanceUnit unit;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final formatted = distance == null ? null : formatDistance(distance!, unit);
    final label = AppColors.resolve(AppColors.label, context);
    final secondary = AppColors.resolve(AppColors.secondaryLabel, context);
    final tertiary = AppColors.resolve(AppColors.tertiaryLabel, context);
    return Semantics(
      label: formatted == null
          ? 'Entfernung unbekannt'
          : 'Entfernung ${formatted.value} ${formatted.unit}',
      hint: onTap == null ? null : 'Doppeltippen wechselt zwischen Meter und Fuß',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        // Schon riesig: Systemschriftgröße nicht noch obendrauf, sonst drückt die
        // Zahl den Kompass auf kleinen Displays zusammen.
        child: MediaQuery.withNoTextScaling(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                formatted?.value ?? '–',
                style: numeralStyle(compact ? 48 : 64, formatted == null ? tertiary : label),
              ),
              if (formatted != null) ...[
                const SizedBox(width: 4),
                Text(
                  formatted.unit,
                  style: TextStyle(
                    fontSize: compact ? 20 : 26,
                    fontWeight: FontWeight.w400,
                    color: secondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Die Karte unter dem Kompass: versteckter Name, Route, Kurs und Peilung.
class TargetCard extends StatelessWidget {
  const TargetCard({
    super.key,
    required this.controller,
    required this.onOpenMaps,
    required this.onChangeCategory,
    required this.headingText,
    required this.bearingText,
    required this.onTarget,
    this.onDetails,
    this.showStats = true,
  });

  /// Kurs/Peilung anzeigen (auf kleinen Displays aus, die Rose zeigt es ohnehin).
  final bool showStats;

  final CompassController controller;
  final void Function(RankedPlace target) onOpenMaps;

  /// Öffnet die Laden-Details (Sortiment, Community).
  final void Function(RankedPlace target)? onDetails;
  final VoidCallback onChangeCategory;
  final String headingText;
  final String bearingText;
  final bool onTarget;

  @override
  Widget build(BuildContext context) {
    final separator = AppColors.resolve(AppColors.separator, context);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: AppColors.resolve(AppColors.card, context),
        shape: continuousCorners(AppColors.cardRadius),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: _content(context),
            ),
          ),
          if (showStats) ...[
            Padding(
              padding: const EdgeInsets.only(left: 16),
              child: Container(height: 0.5, color: separator),
            ),
            IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: _Stat(label: 'Kurs', value: headingText),
                  ),
                  Container(
                    width: 0.5,
                    color: separator,
                    margin: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  Expanded(
                    child: _Stat(
                      label: 'Peilung',
                      value: bearingText,
                      color: onTarget ? AppColors.onTarget : AppColors.accent,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _content(BuildContext context) {
    final target = controller.target;
    if (target == null) {
      if (controller.phase == SearchPhase.error) {
        return Padding(
          key: const ValueKey('error'),
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            width: double.infinity,
            child: CupertinoButton.filled(
              borderRadius: const BorderRadius.all(Radius.circular(100)),
              sizeStyle: CupertinoButtonSize.medium,
              onPressed: controller.retry,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(CupertinoIcons.arrow_clockwise, size: 18),
                  SizedBox(width: 6),
                  Text('Erneut suchen'),
                ],
              ),
            ),
          ),
        );
      }
      if (controller.nothingFound) {
        return Padding(
          key: const ValueKey('nothing'),
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            width: double.infinity,
            child: CupertinoButton(
              color: AppColors.resolve(AppColors.fill, context),
              foregroundColor: AppColors.resolve(AppColors.label, context),
              borderRadius: const BorderRadius.all(Radius.circular(100)),
              sizeStyle: CupertinoButtonSize.medium,
              onPressed: onChangeCategory,
              child: const Text('Andere Kategorie wählen'),
            ),
          ),
        );
      }
      return const _HiddenName(key: ValueKey('loading'), name: null, onReveal: null);
    }
    if (!controller.revealed) {
      return _HiddenName(
        key: const ValueKey('hidden'),
        name: target.place.name,
        onReveal: () {
          HapticFeedback.lightImpact();
          controller.reveal();
        },
      );
    }
    return _RevealedInfo(
      key: const ValueKey('revealed'),
      target: target,
      index: controller.selectedIndex,
      count: controller.targetCount,
      onOpenMaps: () => onOpenMaps(target),
      onDetails: onDetails == null ? null : () => onDetails!(target),
      pinned: controller.pinned,
      onNext: controller.targetCount > 1 || controller.pinned
          ? () {
              HapticFeedback.selectionClick();
              controller.nextTarget();
            }
          : null,
      onHide: controller.hide,
    );
  }
}

/// Name hinter Milchglas – wie ausgeblendete Mitteilungen auf dem Sperrbildschirm.
class _HiddenName extends StatelessWidget {
  const _HiddenName({super.key, required this.name, required this.onReveal});

  /// `null` = noch nichts gefunden.
  final String? name;
  final VoidCallback? onReveal;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.resolve(AppColors.secondaryLabel, context);
    final fill = AppColors.resolve(AppColors.fill, context);
    final loading = name == null;
    return Semantics(
      button: !loading,
      label: loading ? 'Laden wird gesucht' : 'Name verborgen. Aufdecken',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onReveal,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (loading)
                      Container(
                        height: 18,
                        width: 150,
                        margin: const EdgeInsets.symmetric(vertical: 2),
                        decoration: ShapeDecoration(color: fill, shape: continuousCorners(5)),
                      )
                    else
                      ExcludeSemantics(
                        child: ImageFiltered(
                          // decal: Ränder laufen weich aus statt als Kasten.
                          imageFilter: ImageFilter.blur(
                            sigmaX: 6,
                            sigmaY: 6,
                            tileMode: TileMode.decal,
                          ),
                          child: Text(
                            name!,
                            maxLines: 1,
                            overflow: TextOverflow.clip,
                            softWrap: false,
                            style: AppText.headline,
                          ),
                        ),
                      ),
                    const SizedBox(height: 2),
                    Text(
                      loading ? 'Laden wird gesucht …' : 'Antippen, um den Laden zu sehen',
                      style: AppText.footnote.copyWith(color: secondary),
                    ),
                  ],
                ),
              ),
              if (!loading)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: SizedBox.square(
                    dimension: 28,
                    child: Icon(
                      CupertinoIcons.eye,
                      size: 22,
                      color: AppColors.resolve(AppColors.accent, context),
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

class _RevealedInfo extends StatelessWidget {
  const _RevealedInfo({
    super.key,
    required this.target,
    required this.index,
    required this.count,
    required this.onOpenMaps,
    required this.onNext,
    required this.onHide,
    this.onDetails,
    this.pinned = false,
  });

  final RankedPlace target;
  final int index;
  final int count;
  final VoidCallback onOpenMaps;
  final VoidCallback? onNext;
  final VoidCallback onHide;
  final VoidCallback? onDetails;

  /// Auf der Karte gewählt statt „der nächste“.
  final bool pinned;

  @override
  Widget build(BuildContext context) {
    final place = target.place;
    final secondary = AppColors.resolve(AppColors.secondaryLabel, context);
    final details = [place.kindLabel, ?place.address].join(', ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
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
                      style: AppText.headline,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      details,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.footnote.copyWith(color: secondary),
                    ),
                    if (place.openingHours != null) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(CupertinoIcons.clock, size: 13, color: secondary),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              place.openingHours!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.footnote.copyWith(color: secondary),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (onDetails != null)
                Semantics(
                  label: 'Details und Sortiment',
                  button: true,
                  excludeSemantics: true,
                  child: CupertinoButton(
                    padding: const EdgeInsets.all(8),
                    minimumSize: const Size(44, 44),
                    onPressed: onDetails,
                    child: Icon(
                      CupertinoIcons.info_circle,
                      size: 22,
                      color: AppColors.resolve(AppColors.accent, context),
                    ),
                  ),
                ),
              Semantics(
                label: 'Wieder verbergen',
                button: true,
                excludeSemantics: true,
                child: CupertinoButton(
                  padding: const EdgeInsets.all(8),
                  minimumSize: const Size(44, 44),
                  onPressed: onHide,
                  child: Icon(CupertinoIcons.eye_slash, size: 22, color: secondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Row(
              children: [
                Expanded(
                  child: CupertinoButton.filled(
                    borderRadius: const BorderRadius.all(Radius.circular(100)),
                    sizeStyle: CupertinoButtonSize.medium,
                    onPressed: onOpenMaps,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(CupertinoIcons.location_fill, size: 16),
                        SizedBox(width: 6),
                        Text('Route'),
                      ],
                    ),
                  ),
                ),
                if (onNext != null) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: CupertinoButton(
                      color: AppColors.resolve(AppColors.fill, context),
                      foregroundColor: AppColors.resolve(AppColors.label, context),
                      borderRadius: const BorderRadius.all(Radius.circular(100)),
                      sizeStyle: CupertinoButtonSize.medium,
                      onPressed: onNext,
                      child: Text(
                        pinned ? 'Zum Nächsten' : 'Nächster (${index + 1}/$count)',
                        maxLines: 1,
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

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final valueColor = AppColors.resolve(color ?? AppColors.label, context);
    return Semantics(
      label: '$label $value',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        child: Column(
          children: [
            Text(
              label,
              maxLines: 1,
              style: AppText.caption.copyWith(
                color: AppColors.resolve(AppColors.secondaryLabel, context),
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                maxLines: 1,
                style: AppText.headline.copyWith(color: valueColor, fontFeatures: tabularFigures),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kategorie und Einheit, als iOS-Sheet (zum Schließen nach unten ziehen).
Future<PlaceCategory?> showCategorySheet(BuildContext context, CompassController controller) {
  return showCupertinoSheet<PlaceCategory>(
    context: context,
    scrollableBuilder: (context, scrollController) => GlassSheetSurface(
      child: _CategorySheet(controller: controller, scrollController: scrollController),
    ),
  );
}

class _CategorySheet extends StatelessWidget {
  const _CategorySheet({required this.controller, required this.scrollController});

  final CompassController controller;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    const background = Color(0x00000000);
    final secondary = AppColors.resolve(AppColors.secondaryLabel, context);
    final accent = AppColors.resolve(AppColors.accent, context);
    TextStyle headerStyle() => AppText.footnote.copyWith(color: secondary);
    return CupertinoPageScaffold(
      backgroundColor: const Color(0x00000000),
      navigationBar: GlassSheetBar(title: 'Kategorie', onClose: () => Navigator.of(context).pop()),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => ListView(
          controller: scrollController,
          padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 16),
          children: [
            CupertinoListSection.insetGrouped(
              backgroundColor: background,
              topMargin: 8,
              header: Text('Wohin soll die Nadel zeigen?', style: headerStyle()),
              children: [
                for (final category in kCategories)
                  CupertinoListTile(
                    leading: Text(category.emoji, style: const TextStyle(fontSize: 24)),
                    leadingSize: 32,
                    title: Text(category.label),
                    subtitle: Text(
                      category.description,
                      style: AppText.footnote.copyWith(color: secondary),
                    ),
                    trailing: category.id == controller.category.id
                        ? Icon(CupertinoIcons.checkmark_alt, color: accent)
                        : null,
                    onTap: () => Navigator.of(context).pop(category),
                  ),
              ],
            ),
            CupertinoListSection.insetGrouped(
              backgroundColor: background,
              header: Text('Entfernung in', style: headerStyle()),
              hasLeading: false,
              children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: SizedBox(
                    width: double.infinity,
                    child: CupertinoSlidingSegmentedControl<DistanceUnit>(
                      groupValue: controller.unit,
                      onValueChanged: (value) {
                        if (value == null || value == controller.unit) return;
                        HapticFeedback.selectionClick();
                        controller.toggleUnit();
                      },
                      children: const {
                        DistanceUnit.metric: Text('Meter'),
                        DistanceUnit.imperial: Text('Fuß'),
                      },
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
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
        'Ortungsdienste sind aus',
        'Schalte die Ortungsdienste ein, damit die Nadel weiß, wo du stehst.',
        'Einstellungen öffnen',
        controller.openLocationSettings,
      ),
      LocationStatus.deniedForever => (
        'Kein Zugriff auf den Standort',
        'Erlaube den Standort in den Einstellungen („Beim Verwenden der App“) '
            'und schalte „Genauer Standort“ ein.',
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
            Icon(
              CupertinoIcons.location_circle_fill,
              size: 72,
              color: AppColors.resolve(AppColors.accent, context),
            ),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center, style: AppText.title2),
            const SizedBox(height: 8),
            Text(
              text,
              textAlign: TextAlign.center,
              style: AppText.body.copyWith(
                color: AppColors.resolve(AppColors.secondaryLabel, context),
              ),
            ),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              child: CupertinoButton.filled(
                borderRadius: const BorderRadius.all(Radius.circular(100)),
                onPressed: onAction,
                child: Text(action),
              ),
            ),
            if (status != LocationStatus.denied) ...[
              const SizedBox(height: 4),
              CupertinoButton(
                onPressed: controller.requestLocation,
                child: const Text('Erneut prüfen'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
