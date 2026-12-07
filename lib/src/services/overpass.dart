import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/category.dart';
import '../models/place.dart';

/// Fehler, wenn kein Overpass-Server eine brauchbare Antwort liefert.
class OverpassException implements Exception {
  const OverpassException(this.message);

  final String message;

  @override
  String toString() => 'OverpassException: $message';
}

/// Ergebnis einer Umkreissuche.
class SearchResult {
  const SearchResult({
    required this.places,
    required this.radius,
    required this.lat,
    required this.lon,
  });

  final List<Place> places;

  /// Radius in Metern, in dem gesucht wurde.
  final int radius;

  /// Mittelpunkt der Suche.
  final double lat;
  final double lon;
}

/// Sucht Orte in der Nähe. Als Schnittstelle, damit Tests und Demo-Modus
/// keine echten Netzwerkanfragen brauchen.
abstract interface class PlaceSearch {
  /// Sucht die Orte der Kategorie um den Punkt. [isCancelled] wird zwischen den
  /// Teilschritten gefragt; liefert es `true`, bricht die Suche früh ab.
  Future<SearchResult> searchNearest(
    PlaceCategory category,
    double lat,
    double lon, {
    bool Function()? isCancelled,
  });
}

/// Die Suche wurde abgebrochen (z. B. Kategorie gewechselt).
class SearchCancelled implements Exception {
  const SearchCancelled();
}

/// Fragt OpenStreetMap-Daten über die Overpass-API ab (kein API-Key nötig).
class OverpassClient implements PlaceSearch {
  OverpassClient({
    http.Client? client,
    List<Uri>? endpoints,
    this.timeout = const Duration(seconds: 25),
    this.radii = defaultRadii,
  }) : _client = client ?? http.Client(),
       endpoints = endpoints ?? defaultEndpoints;

  /// Öffentliche Overpass-Server; fällt einer aus, wird der nächste probiert.
  static final List<Uri> defaultEndpoints = [
    Uri.parse('https://overpass-api.de/api/interpreter'),
    Uri.parse('https://overpass.private.coffee/api/interpreter'),
    Uri.parse('https://maps.mail.ru/osm/tools/overpass/api/interpreter'),
    Uri.parse('https://overpass.kumi.systems/api/interpreter'),
  ];

  /// Suchradien in Metern: klein anfangen, bei leerem Ergebnis vergrößern.
  static const List<int> defaultRadii = [1500, 4000, 10000, 25000, 50000];

  final http.Client _client;
  final List<Uri> endpoints;

  /// Index des Servers, der zuletzt geantwortet hat – dort wird zuerst gefragt.
  int _preferred = 0;
  final Duration timeout;
  final List<int> radii;

  static const Map<String, String> _headers = {
    'User-Agent': 'Schluckspecht/1.0 (Flutter-App; Kompass zum naechsten Getraenk)',
    'Accept': 'application/json',
  };

  /// Overpass-QL-Abfrage für alle Selektoren der Kategorie im Umkreis.
  static String buildQuery(PlaceCategory category, double lat, double lon, int radius) {
    final around = '(around:$radius,${lat.toStringAsFixed(6)},${lon.toStringAsFixed(6)})';
    final statements = category.selectors.map((s) => '  nwr$s$around;').join('\n');
    return '[out:json][timeout:20];\n(\n$statements\n);\nout center tags;';
  }

  /// Parst eine Overpass-JSON-Antwort.
  static List<Place> parseResponse(Object? decoded) {
    if (decoded is! Map || decoded['elements'] is! List) {
      throw const FormatException('Antwort enthält keine elements');
    }
    final remark = decoded['remark'];
    if (remark is String && remark.contains('runtime error')) {
      throw FormatException('Overpass-Fehler: $remark');
    }
    final places = <Place>[];
    for (final element in decoded['elements'] as List) {
      if (element is Map<String, dynamic>) {
        final place = Place.fromOverpass(element);
        if (place != null) places.add(place);
      }
    }
    return places;
  }

  /// Alle Orte der Kategorie im Radius. Probiert die Server der Reihe nach,
  /// beginnend mit dem, der zuletzt funktioniert hat.
  Future<List<Place>> fetch(
    PlaceCategory category,
    double lat,
    double lon,
    int radius, {
    bool Function()? isCancelled,
  }) async {
    final query = buildQuery(category, lat, lon, radius);
    Object? lastError;
    for (var attempt = 0; attempt < endpoints.length; attempt++) {
      if (isCancelled?.call() ?? false) throw const SearchCancelled();
      final index = (_preferred + attempt) % endpoints.length;
      try {
        final response = await _client
            .post(endpoints[index], headers: _headers, body: {'data': query})
            .timeout(timeout);
        if (response.statusCode != 200) {
          lastError = 'HTTP ${response.statusCode}';
          continue;
        }
        final places = parseResponse(jsonDecode(utf8.decode(response.bodyBytes)));
        _preferred = index;
        return places;
      } on TimeoutException {
        lastError = 'Zeitüberschreitung';
      } on http.ClientException catch (e) {
        lastError = e.message;
      } on FormatException catch (e) {
        lastError = e.message;
      } on Exception catch (e) {
        // z. B. TLS-Fehler im Hotel-WLAN: nächsten Server probieren.
        lastError = e;
      }
    }
    throw OverpassException('Kein Kartenserver erreichbar ($lastError)');
  }

  @override
  Future<SearchResult> searchNearest(
    PlaceCategory category,
    double lat,
    double lon, {
    bool Function()? isCancelled,
  }) async {
    for (final radius in radii) {
      final places = await fetch(category, lat, lon, radius, isCancelled: isCancelled);
      if (places.isNotEmpty) {
        return SearchResult(places: places, radius: radius, lat: lat, lon: lon);
      }
    }
    return SearchResult(places: const [], radius: radii.last, lat: lat, lon: lon);
  }
}
