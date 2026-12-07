/// Ein Ort aus OpenStreetMap.
class Place {
  const Place({required this.id, required this.lat, required this.lon, this.tags = const {}});

  /// Liest ein Element aus einer Overpass-Antwort (`out center tags`).
  /// Gibt `null` zurück, wenn keine Koordinate dabei ist.
  static Place? fromOverpass(Map<String, dynamic> json) {
    double? lat;
    double? lon;
    if (json['lat'] is num && json['lon'] is num) {
      lat = (json['lat'] as num).toDouble();
      lon = (json['lon'] as num).toDouble();
    } else if (json['center'] is Map) {
      final center = json['center'] as Map;
      if (center['lat'] is num && center['lon'] is num) {
        lat = (center['lat'] as num).toDouble();
        lon = (center['lon'] as num).toDouble();
      }
    }
    if (lat == null || lon == null) return null;

    final rawTags = json['tags'];
    final tags = <String, String>{};
    if (rawTags is Map) {
      rawTags.forEach((key, value) {
        if (key != null && value != null) tags['$key'] = '$value';
      });
    }
    return Place(id: '${json['type'] ?? 'node'}/${json['id']}', lat: lat, lon: lon, tags: tags);
  }

  /// OSM-ID, z. B. `node/123`.
  final String id;
  final double lat;
  final double lon;
  final Map<String, String> tags;

  static const Map<String, String> _shopLabels = {
    'alcohol': 'Spirituosen',
    'beverages': 'Getränkemarkt',
    'wine': 'Weinhandlung',
    'kiosk': 'Kiosk',
    'convenience': 'Späti',
    'supermarket': 'Supermarkt',
  };

  static const Map<String, String> _amenityLabels = {
    'fuel': 'Tankstelle',
    'bar': 'Bar',
    'pub': 'Kneipe',
    'biergarten': 'Biergarten',
  };

  /// Art des Ortes auf Deutsch, z. B. „Späti“.
  String get kindLabel => _shopLabels[tags['shop']] ?? _amenityLabels[tags['amenity']] ?? 'Laden';

  bool get hasName => (tags['name'] ?? tags['brand'] ?? '').trim().isNotEmpty;

  /// Anzeigename. Ohne Namen: „Späti ohne Namen“.
  String get name {
    for (final key in const ['name', 'brand', 'operator']) {
      final value = tags[key]?.trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return '$kindLabel ohne Namen';
  }

  /// „Hauptstraße 5, 10115 Berlin“ – oder `null`, wenn nichts eingetragen ist.
  String? get address {
    final street = [
      tags['addr:street'],
      tags['addr:housenumber'],
    ].whereType<String>().where((s) => s.trim().isNotEmpty).join(' ');
    final city = [
      tags['addr:postcode'],
      tags['addr:city'] ?? tags['addr:suburb'],
    ].whereType<String>().where((s) => s.trim().isNotEmpty).join(' ');
    final parts = [street, city].where((s) => s.isNotEmpty).toList();
    return parts.isEmpty ? null : parts.join(', ');
  }

  /// Öffnungszeiten im OSM-Format, z. B. `Mo-Sa 08:00-22:00`.
  String? get openingHours {
    final value = tags['opening_hours']?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  @override
  bool operator ==(Object other) => other is Place && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Place($id, $name)';
}
