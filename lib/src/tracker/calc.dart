// Blutalkohol-Schätzung nach Widmark mit Körperwasser nach Watson.
// Bewusst einfach gehalten: ein Schätzwert, kein Messgerät.
import 'dart:math' as math;

const double alcoholDensity = 0.789; // g/ml
const double bloodWater = 0.8; // Wasseranteil im Blut
const double bloodDensity = 1.055; // kg/l
const double resorptionDeficit = 0.15; // Anteil, der nie im Blut ankommt
const double eliminationPerHour = 0.15; // ‰ pro Stunde bei üblichen Werten (~0,5 ‰)
// Abbau nach Michaelis-Menten: bei niedrigen Werten langsamer, darüber fast konstant.
const double eliminationKm = 0.1; // ‰
const double eliminationVmax = (eliminationPerHour * (eliminationKm + 0.5)) / 0.5; // ‰/h
const int absorptionTailMin = 30; // Nachlauf nach dem letzten Schluck

const int _minuteMs = 60 * 1000;

enum Sex { male, female }

/// Körperdaten für die Rechnung.
class BodyProfile {
  const BodyProfile({required this.sex, required this.weight, this.height, this.age});

  final Sex sex;

  /// kg
  final double weight;

  /// cm
  final double? height;

  /// Jahre
  final double? age;
}

/// Ein Getränk mit Trinkzeitraum (Zeitstempel in ms).
class DrinkIntake {
  const DrinkIntake({required this.start, required this.end, required this.ml, required this.abv});

  final int start;
  final int end;
  final double ml;
  final double abv;
}

/// Gramm reiner Alkohol eines Getränks.
double alcoholGrams(double ml, double abv) => ml * (abv / 100) * alcoholDensity;

/// Gesamtkörperwasser in Litern (Watson), Fallback Widmark-r.
double totalBodyWater(BodyProfile p) {
  final height = p.height;
  final age = p.age;
  if (height != null && height > 0 && age != null && age > 0) {
    if (p.sex == Sex.female) return -2.097 + 0.1069 * height + 0.2466 * p.weight;
    return 2.447 - 0.09516 * age + 0.1074 * height + 0.3362 * p.weight;
  }
  final r = p.sex == Sex.female ? 0.55 : 0.68;
  return (r * p.weight * bloodDensity) / bloodWater;
}

/// ‰ pro aufgenommenem Gramm Alkohol.
double permillePerGram(BodyProfile p) => bloodWater / (bloodDensity * totalBodyWater(p));

class BacPoint {
  const BacPoint(this.t, this.bac);

  final int t;
  final double bac;
}

/// Zeitreihe des geschätzten Promillewerts im Minutenraster.
class BacSeries {
  const BacSeries(this.points);

  static const empty = BacSeries([]);

  final List<BacPoint> points;

  bool get isEmpty => points.isEmpty;

  /// Wert zu einem Zeitpunkt (lineare Interpolation).
  double at(int time) {
    if (points.isEmpty || time <= points.first.t) return 0;
    final last = points.last;
    if (time >= last.t) return last.bac;
    final step = points[1].t - points[0].t;
    final i = (time - points.first.t) ~/ step;
    final p0 = points[i];
    final p1 = i + 1 < points.length ? points[i + 1] : p0;
    final f = (time - p0.t) / step;
    return p0.bac + (p1.bac - p0.bac) * f;
  }

  /// Höchstwert ab einem Zeitpunkt.
  BacPoint peakAfter(int time) {
    var best = BacPoint(time, at(time));
    for (final p in points) {
      if (p.t >= time && p.bac > best.bac) best = p;
    }
    return best;
  }

  /// Höchstwert insgesamt.
  double get maxBac => points.fold(0.0, (m, p) => math.max(m, p.bac));

  /// Erster Zeitpunkt ab [time], ab dem der Wert dauerhaft unter [threshold] liegt.
  int belowFrom(double threshold, int time) {
    if (points.isEmpty) return time;
    int? candidate;
    for (final p in points) {
      if (p.t < time) continue;
      if (p.bac <= threshold) {
        candidate ??= p.t;
      } else {
        candidate = null;
      }
    }
    return candidate ?? points.last.t;
  }
}

class _Window {
  _Window(this.a0, this.a1, this.ratePerMs);

  final int a0;
  final int a1;
  final double ratePerMs;
}

/// Simuliert den Promilleverlauf. [until] verlängert die Reihe mindestens bis dahin.
BacSeries simulate(
  List<DrinkIntake> drinks,
  BodyProfile profile, {
  int until = 0,
  int stepMin = 1,
}) {
  final alcoholic = drinks.where((d) => d.abv > 0 && d.ml > 0).toList();
  if (alcoholic.isEmpty) return BacSeries.empty;

  final k = permillePerGram(profile);
  final step = stepMin * _minuteMs;
  final from = (alcoholic.map((d) => d.start).reduce(math.min) / step).floor() * step;
  final lastAbsorb = alcoholic.map((d) => d.end + absorptionTailMin * _minuteMs).reduce(math.max);
  final hardStop = math.max(until, lastAbsorb) + 36 * 60 * _minuteMs;

  final windows = [
    for (final d in alcoholic)
      () {
        final a0 = d.start;
        final a1 = math.max(d.end, d.start) + absorptionTailMin * _minuteMs;
        final grams = alcoholGrams(d.ml, d.abv) * (1 - resorptionDeficit);
        return _Window(a0, a1, grams / (a1 - a0));
      }(),
  ];

  final stepH = stepMin / 60;
  double eliminate(double c) => (eliminationVmax * c) / (eliminationKm + c) * stepH;
  final points = <BacPoint>[];
  var bac = 0.0;
  var t = from;
  points.add(BacPoint(t, bac));
  while (t < hardStop) {
    final t1 = t + step;
    var grams = 0.0;
    for (final w in windows) {
      final overlap = math.min(t1, w.a1) - math.max(t, w.a0);
      if (overlap > 0) grams += overlap * w.ratePerMs;
    }
    bac += grams * k;
    bac = math.max(0, bac - eliminate(bac));
    if (bac < 0.005 && t1 > lastAbsorb) bac = 0;
    t = t1;
    points.add(BacPoint(t, bac));
    if (bac == 0 && t > lastAbsorb && t >= until) break;
  }
  return BacSeries(points);
}

/// Anzeige mit einer Nachkommastelle und deutschem Komma.
String formatPermille(double bac) {
  final v = math.max(0.0, (bac * 10).round() / 10);
  return v.toStringAsFixed(1).replaceAll('.', ',');
}
