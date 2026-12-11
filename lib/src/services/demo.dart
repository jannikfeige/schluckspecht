import 'dart:async';
import 'dart:math' as math;

import 'package:heading_sensor/heading_sensor.dart';

import '../models/category.dart';
import '../models/place.dart';
import 'overpass.dart';
import 'sources.dart';

/// Demo-Modus für Screenshots und Ausprobieren ohne Sensoren:
/// `flutter run --dart-define=DEMO=true [--dart-define=DEMO_HEADING=95]`.
const bool kDemoMode = bool.fromEnvironment('DEMO');

/// Feste Kompassrichtung im Demo-Modus; leer = langsam hin- und herschwenken.
const String kDemoHeading = String.fromEnvironment('DEMO_HEADING');

const GeoPoint _demoHome = GeoPoint(52.52, 13.405, accuracy: 8);

class DemoLocationSource implements LocationSource {
  const DemoLocationSource();

  @override
  Future<LocationStatus> checkPermission({required bool request}) async => LocationStatus.granted;

  @override
  Future<bool> isPrecise() async => true;

  @override
  Future<GeoPoint?> lastKnown() async => _demoHome;

  @override
  Stream<GeoPoint> positions() => Stream<GeoPoint>.value(_demoHome);

  @override
  Future<void> openAppSettings() async {}

  @override
  Future<void> openLocationSettings() async {}
}

class DemoHeadingSource implements HeadingSource {
  const DemoHeadingSource();

  @override
  Future<bool> isAvailable() async => true;

  @override
  Stream<HeadingReading> readings() {
    final fixed = double.tryParse(kDemoHeading);
    if (fixed != null) {
      return Stream<HeadingReading>.value(
        HeadingReading(heading: fixed, accuracy: 8, isTrueNorth: true),
      );
    }
    return Stream<HeadingReading>.periodic(const Duration(milliseconds: 50), (tick) {
      final t = tick * 0.05;
      final heading = 80 + 70 * math.sin(t / 2.5);
      return HeadingReading(heading: (heading + 360) % 360, accuracy: 8, isTrueNorth: true);
    });
  }

  @override
  Future<void> updateLocation(GeoPoint point) async {}
}

class DemoPlaceSearch implements PlaceSearch, PlaceAreaSearch {
  const DemoPlaceSearch();

  @override
  Future<SearchResult> searchNearest(
    PlaceCategory category,
    double lat,
    double lon, {
    bool Function()? isCancelled,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    Place at(String id, double dNorth, double dEast, Map<String, String> tags) => Place(
      id: 'node/$id',
      lat: lat + dNorth / 111320,
      lon: lon + dEast / (111320 * math.cos(lat * math.pi / 180)),
      tags: tags,
    );
    return SearchResult(
      radius: 1500,
      lat: lat,
      lon: lon,
      places: [
        at('1', -12, 125, {
          'name': 'Späti Sonnenschein',
          'shop': 'convenience',
          'addr:street': 'Rosenthaler Straße',
          'addr:housenumber': '12',
          'addr:postcode': '10119',
          'addr:city': 'Berlin',
          'opening_hours': 'Mo-Su 10:00-04:00',
        }),
        at('2', 210, -90, {'name': 'Spirituosen Kornblume', 'shop': 'alcohol'}),
        at('3', -340, -260, {'shop': 'kiosk'}),
        at('4', 600, 520, {'name': 'Weinkontor Morgenrot', 'shop': 'wine'}),
      ],
    );
  }

  @override
  Future<List<Place>> searchBox(
    Iterable<PlaceCategory> categories,
    double south,
    double west,
    double north,
    double east,
  ) async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    const lat = 52.52;
    const lon = 13.405;
    Place at(String id, double dNorth, double dEast, Map<String, String> tags) => Place(
      id: 'node/$id',
      lat: lat + dNorth / 111320,
      lon: lon + dEast / (111320 * math.cos(lat * math.pi / 180)),
      tags: tags,
    );
    final all = [
      at('1', -12, 125, {
        'name': 'Späti Sonnenschein',
        'shop': 'convenience',
        'addr:street': 'Rosenthaler Straße',
        'addr:housenumber': '12',
        'opening_hours': 'Mo-Su 10:00-04:00',
        'drink:beer': 'yes',
        'drink:wine': 'yes',
      }),
      at('2', 210, -90, {
        'name': 'Spirituosen Kornblume',
        'shop': 'alcohol',
        'drink:spirits': 'yes',
      }),
      at('3', -340, -260, {'shop': 'kiosk'}),
      at('4', 600, 520, {'name': 'Weinkontor Morgenrot', 'shop': 'wine'}),
      at('5', -520, 410, {'name': 'Getränke Hoffmann', 'shop': 'beverages'}),
      at('6', 380, -470, {
        'name': 'Zum Goldenen Hahn',
        'amenity': 'pub',
        'brewery': 'Augustiner;Berliner Kindl',
      }),
      at('7', -150, -620, {'name': 'Aral', 'amenity': 'fuel', 'opening_hours': '24/7'}),
      at('8', 720, -60, {'name': 'Kiez-Späti', 'shop': 'convenience'}),
      at('9', -760, -180, {'name': 'Biergarten am Kanal', 'amenity': 'biergarten'}),
      at('10', 90, 780, {'name': 'Bio-Markt', 'shop': 'supermarket'}),
    ];
    final wanted = {for (final c in categories) ...c.selectors};
    bool matches(Place p) => wanted.any((s) {
      final m = RegExp(r'^\["([^"]+)"="([^"]+)"\]$').firstMatch(s);
      return m != null && p.tags[m.group(1)!] == m.group(2);
    });
    return [
      for (final p in all)
        if (matches(p) && p.lat >= south && p.lat <= north && p.lon >= west && p.lon <= east) p,
    ];
  }
}
