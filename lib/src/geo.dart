import 'dart:math' as math;

/// Mittlerer Erdradius in Metern (IUGG).
const double earthRadiusMeters = 6371008.8;

double toRadians(double degrees) => degrees * math.pi / 180;

double toDegrees(double radians) => radians * 180 / math.pi;

/// Bringt einen Winkel in den Bereich 0 ≤ x < 360.
double normalizeDegrees(double degrees) {
  final value = degrees % 360; // Dart: Ergebnis ist bei positivem Divisor nie negativ.
  return value == 360 ? 0 : value;
}

/// Kleinste Drehung von [from] nach [to] in Grad, im Bereich (-180, 180].
/// Positiv = im Uhrzeigersinn.
double angleDelta(double from, double to) {
  final delta = (to - from) % 360;
  return delta > 180 ? delta - 360 : delta;
}

/// Großkreis-Entfernung zwischen zwei Koordinaten in Metern (Haversine).
double distanceMeters(double lat1, double lon1, double lat2, double lon2) {
  final phi1 = toRadians(lat1);
  final phi2 = toRadians(lat2);
  final dPhi = toRadians(lat2 - lat1);
  final dLambda = toRadians(lon2 - lon1);
  final a =
      math.sin(dPhi / 2) * math.sin(dPhi / 2) +
      math.cos(phi1) * math.cos(phi2) * math.sin(dLambda / 2) * math.sin(dLambda / 2);
  final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  return earthRadiusMeters * c;
}

/// Anfangs-Peilung von Punkt 1 zu Punkt 2 in Grad ab geografisch Nord (0–360).
double bearingDegrees(double lat1, double lon1, double lat2, double lon2) {
  final phi1 = toRadians(lat1);
  final phi2 = toRadians(lat2);
  final dLambda = toRadians(lon2 - lon1);
  final y = math.sin(dLambda) * math.cos(phi2);
  final x = math.cos(phi1) * math.sin(phi2) - math.sin(phi1) * math.cos(phi2) * math.cos(dLambda);
  return normalizeDegrees(toDegrees(math.atan2(y, x)));
}

const List<String> _cardinals = ['N', 'NO', 'O', 'SO', 'S', 'SW', 'W', 'NW'];

/// Himmelsrichtung (deutsch, 8 Sektoren) zu einem Winkel.
String cardinal(double degrees) {
  final index = ((normalizeDegrees(degrees) + 22.5) ~/ 45) % 8;
  return _cardinals[index];
}

enum DistanceUnit { metric, imperial }

/// Entfernung, aufgeteilt in Zahl und Einheit für die große Anzeige.
class FormattedDistance {
  const FormattedDistance(this.value, this.unit);

  final String value;
  final String unit;

  @override
  String toString() => '$value $unit';

  @override
  bool operator ==(Object other) =>
      other is FormattedDistance && other.value == value && other.unit == unit;

  @override
  int get hashCode => Object.hash(value, unit);
}

String _decimal(double value, int digits) => value.toStringAsFixed(digits).replaceAll('.', ',');

/// Formatiert Meter als „126 m“, „1,4 km“, „23 km“ bzw. „412 ft“, „0,4 mi“.
FormattedDistance formatDistance(double meters, DistanceUnit unit) {
  final m = meters.isFinite && meters > 0 ? meters : 0.0;
  switch (unit) {
    case DistanceUnit.metric:
      if (m < 999.5) return FormattedDistance('${m.round()}', 'm');
      final km = m / 1000;
      if (km < 9.95) return FormattedDistance(_decimal(km, 1), 'km');
      return FormattedDistance('${km.round()}', 'km');
    case DistanceUnit.imperial:
      final feet = m * 3.28084;
      if (feet < 999.5) return FormattedDistance('${feet.round()}', 'ft');
      final miles = m / 1609.344;
      if (miles < 9.95) return FormattedDistance(_decimal(miles, 1), 'mi');
      return FormattedDistance('${miles.round()}', 'mi');
  }
}
