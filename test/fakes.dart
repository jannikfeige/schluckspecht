import 'dart:async';

import 'package:heading_sensor/heading_sensor.dart';
import 'package:schluckspecht/src/compass_controller.dart';
import 'package:schluckspecht/src/models/category.dart';
import 'package:schluckspecht/src/models/place.dart';
import 'package:schluckspecht/src/services/overpass.dart';
import 'package:schluckspecht/src/services/sources.dart';

class FakeLocationSource implements LocationSource {
  FakeLocationSource({this.status = LocationStatus.granted, this.afterRequest});

  LocationStatus status;
  bool precise = true;

  /// Status, den eine Nachfrage liefert (sonst [status]).
  LocationStatus? afterRequest;
  final StreamController<GeoPoint> positionsController = StreamController.broadcast();
  int requests = 0;
  int appSettingsOpened = 0;

  int positionsCalls = 0;

  void emit(double lat, double lon, {double accuracy = 5}) =>
      positionsController.add(GeoPoint(lat, lon, accuracy: accuracy));

  @override
  Future<LocationStatus> checkPermission({required bool request}) async {
    if (request) {
      requests++;
      if (afterRequest != null) status = afterRequest!;
    }
    return status;
  }

  @override
  Future<bool> isPrecise() async => precise;

  GeoPoint? last;

  @override
  Future<GeoPoint?> lastKnown() async => last;

  @override
  Stream<GeoPoint> positions() {
    positionsCalls++;
    return positionsController.stream;
  }

  @override
  Future<void> openAppSettings() async => appSettingsOpened++;

  @override
  Future<void> openLocationSettings() async {}
}

class FakeHeadingSource implements HeadingSource {
  FakeHeadingSource({this.available = true});

  bool available;
  final StreamController<HeadingReading> controller = StreamController.broadcast();
  final List<GeoPoint> locations = [];

  void emit(double heading, {double? accuracy = 10}) =>
      controller.add(HeadingReading(heading: heading, accuracy: accuracy, isTrueNorth: true));

  @override
  Future<bool> isAvailable() async => available;

  @override
  Stream<HeadingReading> readings() => controller.stream;

  @override
  Future<void> updateLocation(GeoPoint point) async => locations.add(point);
}

class FakePlaceSearch implements PlaceSearch {
  FakePlaceSearch(this.handler);

  Future<SearchResult> Function(PlaceCategory category, double lat, double lon) handler;
  final List<String> calls = [];
  final List<bool Function()?> cancelChecks = [];

  @override
  Future<SearchResult> searchNearest(
    PlaceCategory category,
    double lat,
    double lon, {
    bool Function()? isCancelled,
  }) {
    calls.add(category.id);
    cancelChecks.add(isCancelled);
    return handler(category, lat, lon);
  }
}

/// Ort [north]/[east] Meter vom Nullpunkt.
Place placeAt(String id, double north, double east, [Map<String, String>? tags]) => Place(
  id: id,
  lat: north / 111195,
  lon: east / 111195,
  tags: tags ?? {'name': 'Laden $id', 'shop': 'kiosk'},
);

SearchResult resultOf(List<Place> places, {int radius = 1500}) =>
    SearchResult(places: places, radius: radius, lat: 0, lon: 0);

CompassController buildController({
  FakeLocationSource? location,
  FakeHeadingSource? heading,
  FakePlaceSearch? search,
  MemorySettingsStore? settings,
  DateTime Function()? clock,
}) => CompassController(
  locationSource: location ?? FakeLocationSource(),
  headingSource: heading ?? FakeHeadingSource(),
  placeSearch:
      search ??
      FakePlaceSearch(
        (c, lat, lon) async => resultOf([placeAt('a', 0, 120), placeAt('b', 300, 0)]),
      ),
  settings: settings ?? MemorySettingsStore(),
  clock: clock,
);
