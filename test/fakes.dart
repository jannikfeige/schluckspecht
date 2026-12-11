import 'dart:async';
import 'dart:typed_data';

import 'package:heading_sensor/heading_sensor.dart';
import 'package:schluckspecht/src/compass_controller.dart';
import 'package:schluckspecht/src/models/category.dart';
import 'package:schluckspecht/src/models/place.dart';
import 'package:schluckspecht/src/services/overpass.dart';
import 'package:schluckspecht/src/party/party_api.dart';
import 'package:schluckspecht/src/services/sources.dart';
import 'package:schluckspecht/src/shops/assortment.dart';
import 'package:schluckspecht/src/shops/shop_reports_api.dart';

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

/// Party-Server-Attrappe: merkt sich Aufrufe, Daten über [state] steuerbar.
class FakePartyApi implements PartyApi {
  FakePartyApi({this.configured = true});

  @override
  final bool configured;
  PartyState? state;
  Object? failWith;
  final List<String> calls = [];
  final List<(double, double)> statuses = [];
  void Function()? onChange;

  Party party(String code) => Party(
    id: 'p1',
    code: code,
    name: 'Testparty',
    endsAt: DateTime.now().add(const Duration(hours: 5)),
  );

  void _check() {
    final e = failWith;
    if (e != null) throw e;
  }

  @override
  Future<Party> create(String name, String displayName, String color) async {
    calls.add('create $name $displayName $color');
    _check();
    return party('ABC123');
  }

  @override
  Future<Party> join(String code, String displayName, String color) async {
    calls.add('join $code $displayName');
    _check();
    return party(code);
  }

  @override
  Future<void> leave(String partyId) async => calls.add('leave');

  @override
  Future<PartyState?> load(String partyId) async {
    calls.add('load');
    _check();
    return state;
  }

  @override
  Future<void> updateStatus(String partyId, double bac, double limit) async =>
      statuses.add((bac, limit));

  @override
  Future<void> post(String partyId, String? body, Uint8List? jpeg) async =>
      calls.add('post $body ${jpeg?.length}');

  @override
  Future<void> react(String partyId, String postId, String emoji, bool on) async =>
      calls.add('react $postId $emoji $on');

  @override
  Future<void> deletePost(String postId) async => calls.add('delete $postId');

  @override
  Future<void> deleteMyData() async {
    calls.add('deleteMyData');
    _check();
  }

  @override
  Future<void Function()> subscribe(String partyId, void Function() onChange) async {
    this.onChange = onChange;
    calls.add('subscribe');
    return () => calls.add('unsubscribe');
  }
}

class FakeShopReportsApi implements ShopReportsApi {
  FakeShopReportsApi({this.configured = true});

  @override
  final bool configured;
  final List<ShopReport> reports = [];
  final List<String> calls = [];

  @override
  Future<List<ShopReport>> load(String osmId) async {
    calls.add('load $osmId');
    return [...reports];
  }

  @override
  Future<void> add(String osmId, DrinkKind kind, String product, int? priceCents) async {
    calls.add('add $osmId ${kind.name} $product $priceCents');
    reports.add(
      ShopReport(
        id: 'r${reports.length}',
        kind: kind,
        product: product,
        priceCents: priceCents,
        createdAt: DateTime.now(),
        confirms: 0,
        disputes: 0,
        mine: true,
        myVote: 0,
      ),
    );
  }

  @override
  Future<void> vote(String reportId, int vote) async => calls.add('vote $reportId $vote');

  @override
  Future<void> delete(String reportId) async => calls.add('delete $reportId');
}

class FakeAreaSearch implements PlaceAreaSearch {
  final List<String> calls = [];
  List<Place> places = [];

  @override
  Future<List<Place>> searchBox(
    Iterable<PlaceCategory> categories,
    double south,
    double west,
    double north,
    double east,
  ) async {
    calls.add(categories.map((c) => c.id).join(','));
    return places;
  }
}
