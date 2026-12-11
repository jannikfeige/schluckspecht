import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../geo.dart';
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

  /// Zum Zwischenspeichern; [maxPlaces] begrenzt auf die nächstgelegenen.
  Map<String, Object?> toJson({int maxPlaces = 40}) {
    final sorted = [...places]
      ..sort(
        (a, b) => distanceMeters(
          lat,
          lon,
          a.lat,
          a.lon,
        ).compareTo(distanceMeters(lat, lon, b.lat, b.lon)),
      );
    return {
      'radius': radius,
      'lat': lat,
      'lon': lon,
      'places': [
        for (final p in sorted.take(maxPlaces))
          {'id': p.id, 'lat': p.lat, 'lon': p.lon, 'tags': p.tags},
      ],
    };
  }

  /// Gegenstück zu [toJson]; `null` bei kaputten Daten.
  static SearchResult? fromJson(Object? json) {
    try {
      if (json is! Map) return null;
      final places = <Place>[
        for (final p in json['places'] as List)
          Place(
            id: (p as Map)['id'] as String,
            lat: (p['lat'] as num).toDouble(),
            lon: (p['lon'] as num).toDouble(),
            tags: {for (final e in (p['tags'] as Map).entries) '${e.key}': '${e.value}'},
          ),
      ];
      return SearchResult(
        places: places,
        radius: (json['radius'] as num).toInt(),
        lat: (json['lat'] as num).toDouble(),
        lon: (json['lon'] as num).toDouble(),
      );
    } catch (_) {
      return null;
    }
  }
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

/// Sucht alle Orte in einem Kartenausschnitt.
abstract interface class PlaceAreaSearch {
  Future<List<Place>> searchBox(
    Iterable<PlaceCategory> categories,
    double south,
    double west,
    double north,
    double east,
  );
}

/// Die Suche wurde abgebrochen (z. B. Kategorie gewechselt).
class SearchCancelled implements Exception {
  const SearchCancelled();
}

/// Fragt OpenStreetMap-Daten über die Overpass-API ab (kein API-Key nötig).
class OverpassClient implements PlaceSearch, PlaceAreaSearch {
  OverpassClient({
    http.Client? client,
    List<Uri>? endpoints,
    this.timeout = const Duration(seconds: 20),
    this.hedgeDelay = const Duration(seconds: 3),
    this.radii = defaultRadii,
  }) : _client = client ?? http.Client(),
       endpoints = endpoints ?? defaultEndpoints;

  /// Öffentliche Overpass-Server. Sie werden gestaffelt parallel gefragt:
  /// der schnellste gewinnt.
  static final List<Uri> defaultEndpoints = [
    Uri.parse('https://overpass-api.de/api/interpreter'),
    Uri.parse('https://overpass.private.coffee/api/interpreter'),
    Uri.parse('https://maps.mail.ru/osm/tools/overpass/api/interpreter'),
    Uri.parse('https://overpass.kumi.systems/api/interpreter'),
  ];

  /// Suchradien in Metern: Bei leerem Ergebnis geht es eine Stufe größer.
  /// Wenige, große Stufen – jede Stufe ist eine eigene Anfrage.
  static const List<int> defaultRadii = [2500, 10000, 50000];

  final http.Client _client;
  final List<Uri> endpoints;

  /// Maximale Wartezeit auf einen einzelnen Server.
  final Duration timeout;

  /// Antwortet ein Server so lange nicht, wird zusätzlich der nächste gefragt.
  final Duration hedgeDelay;
  final List<int> radii;

  /// Index des Servers, der zuletzt am schnellsten war – er kommt zuerst dran.
  int _preferred = 0;

  static const Map<String, String> _headers = {
    'User-Agent': 'Schluckspecht/1.0 (Flutter-App; Kompass zum naechsten Getraenk)',
    'Accept': 'application/json',
  };

  static final RegExp _selector = RegExp(r'^\["([^"]+)"="([^"]+)"\]$');

  /// Overpass-QL-Abfrage für die Kategorie im Umkreis. Selektoren mit demselben
  /// Schlüssel werden zu einem regulären Ausdruck zusammengefasst, damit der
  /// Server den (teuren) Umkreis nur einmal pro Schlüssel durchsucht.
  static String buildQuery(PlaceCategory category, double lat, double lon, int radius) {
    final around = '(around:$radius,${lat.toStringAsFixed(6)},${lon.toStringAsFixed(6)})';
    return _query(category.selectors, around);
  }

  /// Abfrage für einen Kartenausschnitt (Süd, West, Nord, Ost) mit allen
  /// Selektoren der gewählten Kategorien.
  static String buildBoxQuery(
    Iterable<PlaceCategory> categories,
    double south,
    double west,
    double north,
    double east,
  ) {
    String f(double v) => v.toStringAsFixed(5);
    final box = '(${f(south)},${f(west)},${f(north)},${f(east)})';
    final selectors = <String>{for (final c in categories) ...c.selectors};
    return _query(selectors, box, limit: 400);
  }

  static String _query(Iterable<String> selectors, String area, {int? limit}) {
    final byKey = <String, List<String>>{};
    final other = <String>[];
    for (final s in selectors) {
      final m = _selector.firstMatch(s);
      if (m == null) {
        other.add(s);
      } else {
        final values = byKey.putIfAbsent(m.group(1)!, () => []);
        if (!values.contains(m.group(2)!)) values.add(m.group(2)!);
      }
    }
    final filters = [
      for (final MapEntry(:key, :value) in byKey.entries)
        value.length == 1 ? '["$key"="${value.single}"]' : '["$key"~"^(${value.join('|')})\$"]',
      ...other,
    ];
    final statements = filters.map((f) => '  nwr$f$area;').join('\n');
    final out = limit == null ? 'out center tags qt;' : 'out center tags qt $limit;';
    return '[out:json][timeout:15];\n(\n$statements\n);\n$out';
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

  /// Eine Anfrage an einen Server. Wirft bei jedem Problem.
  Future<List<Place>> _ask(Uri endpoint, String query) async {
    final response = await _client
        .post(endpoint, headers: _headers, body: {'data': query})
        .timeout(timeout);
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}', endpoint);
    }
    return parseResponse(jsonDecode(utf8.decode(response.bodyBytes)));
  }

  /// Alle Orte der Kategorie im Radius.
  ///
  /// Gestaffelt parallel: Zuerst wird der zuletzt schnellste Server gefragt.
  /// Antwortet er nicht binnen [hedgeDelay], kommt der nächste dazu; schlägt
  /// einer fehl, sofort der nächste. Die erste brauchbare Antwort gewinnt.
  Future<List<Place>> fetch(
    PlaceCategory category,
    double lat,
    double lon,
    int radius, {
    bool Function()? isCancelled,
  }) {
    return _fetchQuery(buildQuery(category, lat, lon, radius), isCancelled: isCancelled);
  }

  /// Alle Orte der Kategorien im Kartenausschnitt.
  @override
  Future<List<Place>> searchBox(
    Iterable<PlaceCategory> categories,
    double south,
    double west,
    double north,
    double east,
  ) => _fetchQuery(buildBoxQuery(categories, south, west, north, east));

  Future<List<Place>> _fetchQuery(String query, {bool Function()? isCancelled}) {
    if (isCancelled?.call() ?? false) return Future.error(const SearchCancelled());
    final order = [for (var i = 0; i < endpoints.length; i++) (_preferred + i) % endpoints.length];
    final done = Completer<List<Place>>();
    var started = 0;
    var running = 0;
    Object? lastError;
    Timer? hedge;

    void finishWithError() {
      if (done.isCompleted) return;
      done.completeError(OverpassException('Kein Kartenserver erreichbar ($lastError)'));
    }

    void launchNext() {
      hedge?.cancel();
      if (done.isCompleted) return;
      if (isCancelled?.call() ?? false) {
        done.completeError(const SearchCancelled());
        return;
      }
      if (started >= order.length) {
        if (running == 0) finishWithError();
        return;
      }
      final index = order[started++];
      running++;
      hedge = Timer(hedgeDelay, launchNext);
      _ask(endpoints[index], query).then(
        (places) {
          running--;
          if (done.isCompleted) return;
          hedge?.cancel();
          _preferred = index;
          done.complete(places);
        },
        onError: (Object error) {
          running--;
          lastError = error is http.ClientException
              ? error.message
              : error is TimeoutException
              ? 'Zeitüberschreitung'
              : error;
          if (done.isCompleted) return;
          if (started < order.length) {
            launchNext();
          } else if (running == 0) {
            hedge?.cancel();
            finishWithError();
          }
        },
      );
    }

    launchNext();
    return done.future;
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
