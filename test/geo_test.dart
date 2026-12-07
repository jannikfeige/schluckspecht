import 'package:flutter_test/flutter_test.dart';
import 'package:schluckspecht/src/geo.dart';

void main() {
  group('normalizeDegrees', () {
    test('bringt Winkel in 0..360', () {
      expect(normalizeDegrees(0), 0);
      expect(normalizeDegrees(360), 0);
      expect(normalizeDegrees(-10), 350);
      expect(normalizeDegrees(725), 5);
      expect(normalizeDegrees(-725), 355);
    });
  });

  group('angleDelta', () {
    test('nimmt den kurzen Weg über 0°', () {
      expect(angleDelta(350, 10), closeTo(20, 1e-9));
      expect(angleDelta(10, 350), closeTo(-20, 1e-9));
    });
    test('liegt in (-180, 180]', () {
      expect(angleDelta(0, 180), 180);
      expect(angleDelta(180, 0), 180);
      expect(angleDelta(90, 90), 0);
      expect(angleDelta(0, 270), -90);
    });
  });

  group('distanceMeters', () {
    test('Berlin Hbf – Hamburg Hbf ≈ 255 km', () {
      final d = distanceMeters(52.5251, 13.3694, 53.5530, 10.0069);
      expect(d, closeTo(255000, 3000));
    });
    test('1° Breite ≈ 111,2 km', () {
      expect(distanceMeters(0, 0, 1, 0), closeTo(111195, 50));
    });
    test('gleicher Punkt = 0', () {
      expect(distanceMeters(48.1, 11.5, 48.1, 11.5), 0);
    });
  });

  group('bearingDegrees', () {
    test('Hauptrichtungen', () {
      expect(bearingDegrees(0, 0, 1, 0), closeTo(0, 1e-6));
      expect(bearingDegrees(0, 0, 0, 1), closeTo(90, 1e-6));
      expect(bearingDegrees(0, 0, -1, 0), closeTo(180, 1e-6));
      expect(bearingDegrees(0, 0, 0, -1), closeTo(270, 1e-6));
    });
    test('Berlin → Hamburg liegt nordwestlich', () {
      final b = bearingDegrees(52.5251, 13.3694, 53.5530, 10.0069);
      expect(b, inInclusiveRange(295, 305));
    });
  });

  test('cardinal', () {
    expect(cardinal(0), 'N');
    expect(cardinal(22), 'N');
    expect(cardinal(23), 'NO');
    expect(cardinal(90), 'O');
    expect(cardinal(135), 'SO');
    expect(cardinal(180), 'S');
    expect(cardinal(225), 'SW');
    expect(cardinal(270), 'W');
    expect(cardinal(315), 'NW');
    expect(cardinal(359), 'N');
    expect(cardinal(-45), 'NW');
  });

  group('formatDistance', () {
    test('metrisch', () {
      expect(formatDistance(0, DistanceUnit.metric), const FormattedDistance('0', 'm'));
      expect(formatDistance(126.4, DistanceUnit.metric), const FormattedDistance('126', 'm'));
      expect(formatDistance(999.4, DistanceUnit.metric), const FormattedDistance('999', 'm'));
      expect(formatDistance(999.6, DistanceUnit.metric), const FormattedDistance('1,0', 'km'));
      expect(formatDistance(1449, DistanceUnit.metric), const FormattedDistance('1,4', 'km'));
      expect(formatDistance(9960, DistanceUnit.metric), const FormattedDistance('10', 'km'));
      expect(formatDistance(23400, DistanceUnit.metric), const FormattedDistance('23', 'km'));
    });
    test('imperial', () {
      expect(formatDistance(38.4, DistanceUnit.imperial), const FormattedDistance('126', 'ft'));
      expect(formatDistance(400, DistanceUnit.imperial), const FormattedDistance('0,2', 'mi'));
      expect(formatDistance(20000, DistanceUnit.imperial), const FormattedDistance('12', 'mi'));
    });
    test('kaputte Werte werden 0', () {
      expect(formatDistance(double.nan, DistanceUnit.metric).value, '0');
      expect(formatDistance(-5, DistanceUnit.metric).value, '0');
    });
  });
}
