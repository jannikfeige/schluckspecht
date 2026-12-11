import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'calc.dart';
import 'drinks.dart';
import 'tracker_model.dart';

const int _minuteMs = 60 * 1000;

/// Ab diesem Anteil des Limits wird gewarnt.
const double warnRatio = 0.7;

enum Level { ok, warn, over }

Level levelOf(double value, double limit) {
  if (value >= limit) return Level.over;
  if (value >= limit * warnRatio) return Level.warn;
  return Level.ok;
}

/// Momentaufnahme: alles, was die Oberfläche zum Anzeigen braucht.
class TrackerSnapshot {
  const TrackerSnapshot({
    required this.now,
    required this.series,
    required this.bac,
    required this.peak,
    required this.alcoholic,
    required this.water,
    required this.sinceWater,
    required this.limit,
    required this.sober,
    required this.under05,
  });

  final int now;
  final BacSeries series;
  final double bac;
  final BacPoint peak;
  final List<DrinkEntry> alcoholic;
  final List<DrinkEntry> water;

  /// Alkoholische Getränke seit dem letzten Wasser.
  final int sinceWater;
  final double limit;

  /// Ab wann wieder 0,0 ‰ bzw. unter 0,5 ‰.
  final int sober;
  final int under05;

  Level get level => levelOf(bac, limit);

  /// Höchstwert bis jetzt bzw. erwartet.
  double get eveningPeak => math.max(
    series.points.where((p) => p.t <= now).fold(0.0, (m, p) => math.max(m, p.bac)),
    peak.bac,
  );
}

/// Hinweis beim Erreichen von Warn- oder Limit-Schwelle.
class LimitAlert {
  const LimitAlert(this.level, this.message);

  final Level level;
  final String message;
}

/// Zustand und Aktionen des Promille-Trackers.
class TrackerController extends ChangeNotifier {
  TrackerController({TrackerStorage? storage, DateTime Function()? clock})
    : storage = storage ?? PrefsTrackerStorage(),
      _clock = clock ?? DateTime.now;

  final TrackerStorage storage;
  final DateTime Function() _clock;

  TrackerData? _data;
  bool _loading = false;
  bool _disposed = false;

  int get now => _clock().millisecondsSinceEpoch;

  bool get loaded => _data != null;
  TrackerProfile? get profile => _data?.profile;
  Evening? get evening => _data?.evening;
  List<ArchivedEvening> get archive => List.unmodifiable(_data?.archive ?? const []);

  Future<void> load() async {
    if (_data != null || _loading) return;
    _loading = true;
    final text = await storage.load();
    final data = TrackerData.decode(text, now);
    if (data.rollOver(now)) unawaited(storage.save(data.encode()));
    _data = data;
    _loading = false;
    _notify();
  }

  /// Prüft, ob der Abend vorbei ist (nach 12 h ohne Getränk). Für den Start und Resume.
  void refresh() {
    final data = _data;
    if (data == null) return;
    if (data.rollOver(now)) _save();
    _notify();
  }

  TrackerSnapshot? compute([int? at]) {
    final data = _data;
    final p = data?.profile;
    if (data == null || p == null) return null;
    final t = at ?? now;
    final drinks = data.evening.drinks;
    final series = simulate([for (final d in drinks) d.intake], p.body, until: t);
    final alcoholic = drinks.where((d) => !d.isWater).toList();
    final water = drinks.where((d) => d.isWater).toList();
    final lastWater = water.isEmpty ? null : water.map((d) => d.end).reduce(math.max);
    final sinceWater = alcoholic.where((d) => lastWater == null || d.end > lastWater).length;
    return TrackerSnapshot(
      now: t,
      series: series,
      bac: series.at(t),
      peak: series.peakAfter(t),
      alcoholic: alcoholic,
      water: water,
      sinceWater: sinceWater,
      limit: p.limit,
      sober: series.isEmpty ? t : series.belowFrom(0, t),
      under05: series.isEmpty ? t : series.belowFrom(0.5, t),
    );
  }

  void saveProfile(TrackerProfile profile) {
    final data = _data ??= TrackerData(evening: Evening.start(now));
    data.profile = profile;
    _save();
    _notify();
  }

  /// Baut einen Eintrag. [alreadyDone]: schon getrunken (endet jetzt) oder fängt jetzt an.
  DrinkEntry draft(
    DrinkDef def, {
    required bool alreadyDone,
    required int durationMin,
    double? ml,
    double? abv,
  }) {
    final t = now;
    final realMl = ml ?? def.ml;
    final realAbv = abv ?? def.abv;
    final dur = def.abv == 0 ? 1 : durationMin;
    final start = alreadyDone ? t - dur * _minuteMs : t;
    final custom = realMl != def.ml || realAbv != def.abv;
    return DrinkEntry(
      id: newId(),
      drinkId: def.id,
      name: def.name,
      size: custom ? '${_plain(realMl)} ml' : def.size,
      ml: realMl,
      abv: realAbv,
      start: start,
      end: start + dur * _minuteMs,
    );
  }

  DrinkEntry draftWater() => draft(waterDrink, alreadyDone: false, durationMin: 1);

  /// Vorschau: wohin der Wert mit [entry] steigt.
  BacPoint? previewPeak(DrinkEntry entry) {
    final data = _data;
    final p = data?.profile;
    if (data == null || p == null || entry.isWater) return null;
    final t = now;
    final s = simulate(
      [for (final d in data.evening.drinks) d.intake, entry.intake],
      p.body,
      until: t,
    );
    return s.peakAfter(t);
  }

  /// Trägt ein Getränk ein. Gibt einen Hinweis zurück, wenn dadurch Warn- oder
  /// Limit-Schwelle erreicht wird (nur einmal pro Abend).
  LimitAlert? add(DrinkEntry entry) {
    final data = _data;
    if (data == null) return null;
    data.evening.drinks.add(entry);
    final alert = checkAlerts();
    _save();
    _notify();
    return alert;
  }

  void remove(String id) {
    final data = _data;
    if (data == null) return;
    data.evening.drinks.removeWhere((d) => d.id == id);
    _save();
    _notify();
  }

  /// Prüft, ob gerade eine Schwelle erreicht ist, die noch nicht gemeldet wurde.
  LimitAlert? checkAlerts() {
    final c = compute();
    final e = _data?.evening;
    if (c == null || e == null) return null;
    final level = c.level;
    LimitAlert? alert;
    if (level == Level.over && !e.alertOver) {
      e.alertOver = e.alertWarn = true;
      alert = LimitAlert(level, 'Du hast dein Limit von ${formatPermille(c.limit)} ‰ erreicht.');
    } else if (level == Level.warn && !e.alertWarn) {
      e.alertWarn = true;
      alert = LimitAlert(
        level,
        'Du bist bei etwa ${formatPermille(c.bac)} ‰, kurz vor deinem Limit.',
      );
    }
    if (alert != null) _save();
    return alert;
  }

  void endEvening() {
    final data = _data;
    final c = compute();
    if (data == null) return;
    final pastPeak = c == null
        ? 0.0
        : c.series.points.where((p) => p.t <= c.now).fold(0.0, (m, p) => math.max(m, p.bac));
    data.archiveEvening(endedAt: now, peak: pastPeak, now: now);
    _save();
    _notify();
  }

  void _save() {
    final data = _data;
    if (data != null) unawaited(storage.save(data.encode()));
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

String _plain(double v) =>
    (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString()).replaceAll('.', ',');
