import 'dart:math' as math;

import '../geo.dart';
import '../models/place.dart';
import 'overpass.dart';

/// Ein Ort mit Entfernung und Peilung vom aktuellen Standort.
class RankedPlace {
  const RankedPlace({required this.place, required this.distance, required this.bearing});

  final Place place;

  /// Meter.
  final double distance;

  /// Grad ab geografisch Nord.
  final double bearing;
}

/// Sortiert Orte nach Entfernung. Doppelt eingetragene Läden (gleicher Name,
/// weniger als [duplicateMeters] auseinander – z. B. als Punkt *und* Gebäude
/// gemappt) werden nur einmal gezeigt.
List<RankedPlace> rankPlaces(
  Iterable<Place> places,
  double lat,
  double lon, {
  double duplicateMeters = 40,
}) {
  final ranked = [
    for (final place in places)
      RankedPlace(
        place: place,
        distance: distanceMeters(lat, lon, place.lat, place.lon),
        bearing: bearingDegrees(lat, lon, place.lat, place.lon),
      ),
  ]..sort((a, b) => a.distance.compareTo(b.distance));

  final kept = <RankedPlace>[];
  for (final candidate in ranked) {
    final duplicate =
        candidate.place.hasName &&
        kept.any(
          (k) =>
              k.place.hasName &&
              k.place.name.toLowerCase() == candidate.place.name.toLowerCase() &&
              distanceMeters(k.place.lat, k.place.lon, candidate.place.lat, candidate.place.lon) <
                  duplicateMeters,
        );
    if (!duplicate) kept.add(candidate);
  }
  return kept;
}

/// Muss neu gesucht werden, weil der Nutzer sich bewegt hat?
///
/// Alles, was bei der letzten Suche außerhalb des Radius lag, ist vom aktuellen
/// Standort mindestens `radius - bewegt` entfernt. Solange der nächste bekannte
/// Ort näher ist, kann es also keinen unbekannten noch näheren geben.
bool needsRefetch({
  required SearchResult result,
  required double lat,
  required double lon,
  required double? nearestDistance,
}) {
  final moved = distanceMeters(result.lat, result.lon, lat, lon);
  // Kaum bewegt: Eine neue Suche vom (fast) selben Punkt brächte nichts Neues. Das
  // fängt auch Gebäude ab, deren Mittelpunkt knapp außerhalb des Radius liegt.
  if (moved < math.max(30.0, result.radius * 0.02)) return false;
  if (nearestDistance == null) {
    // Nichts gefunden: erst nach einer ordentlichen Strecke wieder fragen.
    return moved > result.radius / 10;
  }
  return nearestDistance > result.radius - moved;
}
