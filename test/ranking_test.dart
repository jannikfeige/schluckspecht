import 'package:flutter_test/flutter_test.dart';
import 'package:schluckspecht/src/models/place.dart';
import 'package:schluckspecht/src/services/overpass.dart';
import 'package:schluckspecht/src/services/ranking.dart';

/// Ort [north]/[east] Meter vom Nullpunkt (am Äquator: 1° ≈ 111 195 m).
Place at(String id, double north, double east, [Map<String, String> tags = const {}]) =>
    Place(id: id, lat: north / 111195, lon: east / 111195, tags: tags);

void main() {
  group('rankPlaces', () {
    test('sortiert nach Entfernung und berechnet Peilung', () {
      final ranked = rankPlaces([at('far', 500, 0), at('near', 0, 100), at('mid', -200, 0)], 0, 0);
      expect(ranked.map((r) => r.place.id), ['near', 'mid', 'far']);
      expect(ranked[0].distance, closeTo(100, 1));
      expect(ranked[0].bearing, closeTo(90, 0.5));
      expect(ranked[1].bearing, closeTo(180, 0.5));
      expect(ranked[2].bearing, closeTo(0, 0.5));
    });

    test('doppelt gemappte Läden (Punkt + Gebäude) erscheinen einmal', () {
      final ranked = rankPlaces(
        [
          at('node/1', 0, 100, {'name': 'Späti Eck'}),
          at('way/1', 0, 110, {'name': 'späti eck'}),
          at('node/2', 0, 120, {'name': 'Anderer'}),
          at('node/3', 0, 300, {'name': 'Späti Eck'}), // gleiche Kette, anderer Ort
        ],
        0,
        0,
      );
      expect(ranked.map((r) => r.place.id), ['node/1', 'node/2', 'node/3']);
    });

    test('namenlose Orte werden nie zusammengelegt', () {
      final ranked = rankPlaces([at('a', 0, 100), at('b', 0, 105)], 0, 0);
      expect(ranked, hasLength(2));
    });
  });

  group('needsRefetch', () {
    const result = SearchResult(places: [], radius: 1500, lat: 0, lon: 0);

    test('stillstehen → nicht neu suchen', () {
      expect(needsRefetch(result: result, lat: 0, lon: 0, nearestDistance: 300), isFalse);
    });

    test('nächster bekannter Ort näher als Radius minus Weg → nicht neu suchen', () {
      // 500 m gelaufen, nächster Ort 900 m entfernt, 1500 − 500 = 1000 > 900
      expect(
        needsRefetch(result: result, lat: 500 / 111195, lon: 0, nearestDistance: 900),
        isFalse,
      );
    });

    test('es könnte einen unbekannten näheren Ort geben → neu suchen', () {
      // 800 m gelaufen, nächster Ort 900 m entfernt, 1500 − 800 = 700 < 900
      expect(needsRefetch(result: result, lat: 800 / 111195, lon: 0, nearestDistance: 900), isTrue);
    });

    test('nichts gefunden → erst nach einem Zehntel des Radius', () {
      const empty = SearchResult(places: [], radius: 50000, lat: 0, lon: 0);
      expect(
        needsRefetch(result: empty, lat: 1000 / 111195, lon: 0, nearestDistance: null),
        isFalse,
      );
      expect(
        needsRefetch(result: empty, lat: 6000 / 111195, lon: 0, nearestDistance: null),
        isTrue,
      );
    });
  });
}
