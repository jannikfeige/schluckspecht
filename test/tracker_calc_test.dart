import 'package:flutter_test/flutter_test.dart';
import 'package:schluckspecht/src/tracker/calc.dart';

// Dieselben Fälle wie tests/calc.test.mjs im alten Promille-Tracker.
const _min = 60 * 1000;
const man = BodyProfile(sex: Sex.male, weight: 80, height: 180, age: 30);
const woman = BodyProfile(sex: Sex.female, weight: 60, height: 168, age: 28);
final t0 = DateTime.utc(2026, 1, 1, 20).millisecondsSinceEpoch;

void main() {
  test('Alkoholmenge eines Biers (0,5 l, 5 %) ist rund 20 g', () {
    expect((alcoholGrams(500, 5) - 19.7).abs(), lessThan(0.1));
  });

  test('Körperwasser nach Watson liegt im plausiblen Bereich', () {
    expect(totalBodyWater(man), inExclusiveRange(40, 50));
    expect(totalBodyWater(woman), lessThan(totalBodyWater(man)));
  });

  test('Ein Bier bringt einen 80-kg-Mann auf etwa 0,15–0,3 ‰', () {
    final s = simulate(
      [DrinkIntake(start: t0, end: t0 + 30 * _min, ml: 500, abv: 5)],
      man,
      until: t0,
    );
    final peak = s.peakAfter(t0);
    expect(peak.bac, inExclusiveRange(0.15, 0.3));
    expect(peak.t, greaterThan(t0 + 30 * _min));
    expect(peak.t, lessThanOrEqualTo(t0 + 60 * _min));
  });

  test('Gleiche Menge wirkt bei einer leichteren Frau stärker', () {
    final d = [DrinkIntake(start: t0, end: t0 + 30 * _min, ml: 200, abv: 12)];
    final a = simulate(d, man, until: t0).peakAfter(t0).bac;
    final b = simulate(d, woman, until: t0).peakAfter(t0).bac;
    expect(b, greaterThan(a));
  });

  test('Abbau von rund 0,15 ‰ pro Stunde, danach wieder 0', () {
    final s = simulate(
      [
        DrinkIntake(start: t0, end: t0 + 15 * _min, ml: 40, abv: 40),
        DrinkIntake(start: t0, end: t0 + 15 * _min, ml: 500, abv: 5),
      ],
      man,
      until: t0,
    );
    final peak = s.peakAfter(t0);
    final later = s.at(peak.t + 60 * _min);
    expect((peak.bac - later - 0.15).abs(), lessThan(0.02), reason: '${peak.bac} → $later');
    final sober = s.belowFrom(0, t0);
    expect(s.at(sober + _min), 0);
  });

  test('Wasser zählt nicht als Alkohol', () {
    final s = simulate([DrinkIntake(start: t0, end: t0 + _min, ml: 300, abv: 0)], man);
    expect(s.points, isEmpty);
    expect(s.at(t0 + 10 * _min), 0);
  });

  test('Anzeigeformat mit deutschem Komma', () {
    expect(formatPermille(0.44), '0,4');
    expect(formatPermille(1.26), '1,3');
    expect(formatPermille(-0.01), '0,0');
  });

  test('Ohne Größe und Alter: Widmark-Faktor', () {
    const p = BodyProfile(sex: Sex.female, weight: 60);
    expect(totalBodyWater(p), closeTo(0.55 * 60 * bloodDensity / bloodWater, 1e-9));
  });
}
