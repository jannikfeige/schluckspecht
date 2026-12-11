import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:heading_sensor/heading_sensor.dart';

import 'geo.dart';
import 'models/category.dart';
import 'models/place.dart';
import 'services/overpass.dart';
import 'services/ranking.dart';
import 'services/sources.dart';

enum SearchPhase { idle, searching, done, error }

/// Hält den gesamten Zustand der Kompass-Ansicht: Standort, Richtung,
/// Kategorie, Suchergebnis und Auswahl.
class CompassController extends ChangeNotifier {
  CompassController({
    required this.locationSource,
    required this.headingSource,
    required this.placeSearch,
    required this.settings,
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  final LocationSource locationSource;
  final HeadingSource headingSource;
  final PlaceSearch placeSearch;
  final SettingsStore settings;
  final DateTime Function() _now;

  /// Wie viele der nächsten Orte man mit „Nächster“ durchblättern kann.
  static const int maxTargets = 10;

  /// Ab diesem Fehler (Grad) wird ein Kalibrierungshinweis gezeigt.
  static const double calibrationThreshold = 30;

  LocationStatus? _locationStatus;
  GeoPoint? _position;
  HeadingReading? _heading;
  bool _compassAvailable = true;
  PlaceCategory _category = kCategories.first;
  DistanceUnit _unit = DistanceUnit.metric;
  SearchPhase _phase = SearchPhase.idle;
  SearchResult? _result;
  String? _errorMessage;
  List<RankedPlace> _ranked = const [];
  int _selected = 0;

  /// Auf der Karte gewählter Laden: Die Nadel zeigt dann dorthin statt zum nächsten.
  Place? _pinned;
  bool _revealed = false;
  bool _preciseLocation = true;

  bool _started = false;
  bool _paused = false;
  bool _disposed = false;
  int _generation = 0;
  DateTime? _lastSearchAt;
  GeoPoint? _declinationPoint;
  StreamSubscription<GeoPoint>? _positionSub;
  StreamSubscription<HeadingReading>? _headingSub;
  Timer? _positionRetry;
  Duration _positionRetryDelay = _minRetryDelay;
  Timer? _searchRecheck;

  /// Wo die letzte Suche gestartet wurde.
  GeoPoint? _lastSearchPoint;

  /// Gespeichertes Ergebnis vom letzten Mal: wird beim Start sofort gezeigt,
  /// während im Hintergrund frisch gesucht wird.
  ({String categoryId, DateTime at, SearchResult result})? _cached;

  /// So alt darf das gespeicherte Ergebnis höchstens sein.
  static const Duration maxCacheAge = Duration(hours: 12);

  static const Duration _minRetryDelay = Duration(seconds: 3);
  static const Duration _maxRetryDelay = Duration(seconds: 60);
  static const Duration _refetchThrottle = Duration(seconds: 15);
  static const Duration _errorRetryDelay = Duration(seconds: 30);

  /// Ab dieser GPS-Ungenauigkeit (Meter) wird gewarnt.
  static const double coarseAccuracyMeters = 500;

  /// `null`, solange die Berechtigung noch geprüft wird.
  LocationStatus? get locationStatus => _locationStatus;
  GeoPoint? get position => _position;
  HeadingReading? get heading => _heading;
  bool get compassAvailable => _compassAvailable;
  PlaceCategory get category => _category;
  DistanceUnit get unit => _unit;
  SearchPhase get phase => _phase;
  SearchResult? get result => _result;
  String? get errorMessage => _errorMessage;
  List<RankedPlace> get ranked => _ranked;
  bool get revealed => _revealed;

  /// Nur ungefährer Standort erlaubt oder GPS sehr ungenau: Richtung und
  /// Entfernung können weit daneben liegen.
  bool get approximateLocation =>
      !_preciseLocation || (_position?.accuracy ?? 0) > coarseAccuracyMeters;

  /// Suche läuft und es gibt noch nichts anzuzeigen.
  bool get searchingWithoutTarget => _phase == SearchPhase.searching && target == null;

  /// Läuft gerade eine Suche, obwohl schon ein Ziel angezeigt werden kann?
  bool get refreshing => _phase == SearchPhase.searching && target != null;

  int get targetCount => math.min(_ranked.length, maxTargets);

  /// Index des angezeigten Ziels (0 = das nächste).
  int get selectedIndex => targetCount == 0 ? 0 : _selected.clamp(0, targetCount - 1);

  /// Das Ziel, auf das die Nadel zeigt.
  RankedPlace? get target {
    final pin = _pinned;
    final p = _position;
    if (pin != null && p != null) {
      return RankedPlace(
        place: pin,
        distance: distanceMeters(p.lat, p.lon, pin.lat, pin.lon),
        bearing: bearingDegrees(p.lat, p.lon, pin.lat, pin.lon),
      );
    }
    return targetCount == 0 ? null : _ranked[selectedIndex];
  }

  /// Zeigt die Nadel auf einen bestimmten (z. B. auf der Karte gewählten) Laden?
  bool get pinned => _pinned != null;

  /// Nadel auf diesen Laden richten. Der Name ist dann schon bekannt.
  void pin(Place place) {
    _pinned = place;
    _revealed = true;
    _notify();
  }

  /// Zurück zum jeweils nächsten Laden.
  void unpin() {
    if (_pinned == null) return;
    _pinned = null;
    _selected = 0;
    _notify();
  }

  /// Nichts im größten Suchradius gefunden.
  bool get nothingFound => _phase == SearchPhase.done && _ranked.isEmpty;

  bool get needsCalibration {
    final accuracy = _heading?.accuracy;
    return accuracy != null && accuracy > calibrationThreshold;
  }

  /// Winkel, um den die Nadel vom oberen Bildschirmrand abweicht
  /// (positiv = im Uhrzeigersinn). Ohne Kompass bezogen auf Nord.
  double? get relativeBearing {
    final t = target;
    if (t == null) return null;
    return angleDelta(_heading?.heading ?? 0, t.bearing);
  }

  // region Lebenszyklus

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _category = categoryById(await settings.loadCategoryId());
    _unit = await settings.loadUnit() ?? DistanceUnit.metric;
    _cached = await _loadCache();
    if (_disposed) return;
    _notify();
    _startHeading();
    await _initLocation(request: true);
  }

  /// App geht in den Hintergrund: Sensoren aus, Akku schonen.
  void pause() {
    if (!_started || _paused) return;
    _paused = true;
    _positionRetry?.cancel();
    _searchRecheck?.cancel();
    _positionSub?.cancel();
    _positionSub = null;
    _headingSub?.cancel();
    _headingSub = null;
  }

  /// App ist wieder vorne: Sensoren an, Berechtigung neu prüfen
  /// (vielleicht wurde sie in den Einstellungen geändert).
  Future<void> resume() async {
    if (!_started || _disposed) return;
    if (!_paused) {
      // Nur kurz inaktiv (Schnelleinstellungen, Systemdialog): Wenn der Standort
      // fehlte, nachsehen, ob er jetzt da ist – ohne erneut zu fragen.
      if (_locationStatus != null && _locationStatus != LocationStatus.granted) {
        await _initLocation(request: false);
      }
      return;
    }
    _paused = false;
    _startHeading();
    await _initLocation(request: false);
  }

  @override
  void dispose() {
    _disposed = true;
    _positionRetry?.cancel();
    _searchRecheck?.cancel();
    _positionSub?.cancel();
    _headingSub?.cancel();
    super.dispose();
  }

  // endregion

  // region Aktionen

  Future<void> setCategory(PlaceCategory category) async {
    if (category.id == _category.id) return;
    _category = category;
    _pinned = null;
    _generation++;
    _searchRecheck?.cancel();
    _result = null;
    _ranked = const [];
    _selected = 0;
    _revealed = false;
    _phase = SearchPhase.idle;
    _errorMessage = null;
    _notify();
    unawaited(settings.saveCategoryId(category.id));
    final p = _position;
    if (p != null) await _search(p);
  }

  Future<void> cycleCategory(int direction) {
    final index = kCategories.indexWhere((c) => c.id == _category.id);
    final next = (index + direction) % kCategories.length;
    return setCategory(kCategories[next]);
  }

  void toggleUnit() {
    _unit = _unit == DistanceUnit.metric ? DistanceUnit.imperial : DistanceUnit.metric;
    unawaited(settings.saveUnit(_unit));
    _notify();
  }

  void reveal() {
    if (_revealed) return;
    _revealed = true;
    _notify();
  }

  void hide() {
    if (!_revealed) return;
    _revealed = false;
    _notify();
  }

  /// Springt zum nächstweiter entfernten Ziel (und am Ende wieder zum nächsten).
  void nextTarget() {
    if (_pinned != null) return unpin();
    if (targetCount < 2) return;
    _selected = (selectedIndex + 1) % targetCount;
    _notify();
  }

  /// Standort-Berechtigung (erneut) anfragen.
  Future<void> requestLocation() => _initLocation(request: true);

  Future<void> openAppSettings() => locationSource.openAppSettings();

  /// Hilft, vom ungefähren auf den genauen Standort zu wechseln.
  Future<void> fixApproximateLocation() => locationSource.openAppSettings();

  Future<void> openLocationSettings() => locationSource.openLocationSettings();

  /// Erneut suchen, z. B. nach einem Netzwerkfehler.
  Future<void> retry() async {
    if (_locationStatus != LocationStatus.granted) {
      await _initLocation(request: true);
      return;
    }
    final p = _position;
    if (p != null) await _search(p);
  }

  // endregion

  // region Interna

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _startHeading() {
    _headingSub?.cancel();
    _headingSub = headingSource.readings().listen(
      (reading) {
        _heading = reading;
        _compassAvailable = true;
        _notify();
      },
      onError: (Object _) {
        _compassAvailable = false;
        _notify();
      },
    );
    headingSource.isAvailable().then((available) {
      if (!available && !_disposed) {
        _compassAvailable = false;
        _notify();
      }
    }, onError: (Object _) {});
  }

  Future<void> _initLocation({required bool request}) async {
    LocationStatus status;
    try {
      status = await locationSource.checkPermission(request: request);
    } catch (_) {
      status = LocationStatus.denied;
    }
    if (_disposed || _paused) return;
    if (status == LocationStatus.granted) {
      try {
        _preciseLocation = await locationSource.isPrecise();
      } catch (_) {
        _preciseLocation = true;
      }
      if (_disposed || _paused) return;
    }
    _locationStatus = status;
    _notify();
    if (status == LocationStatus.granted) _startPositions();
  }

  void _startPositions() {
    if (_positionSub != null) return;
    _positionSub = locationSource.positions().listen(_onPosition, onError: _onPositionError);
    locationSource.lastKnown().then((last) {
      if (last != null && _position == null && !_disposed) _onPosition(last);
    }, onError: (Object _) {});
  }

  void _onPositionError(Object error) {
    _positionSub?.cancel();
    _positionSub = null;
    // Warten (jedes Mal doppelt so lange, max. 1 min), dann neu prüfen –
    // z. B. wurden die Ortungsdienste ausgeschaltet.
    _positionRetry?.cancel();
    final delay = _positionRetryDelay;
    _positionRetryDelay = delay * 2 > _maxRetryDelay ? _maxRetryDelay : delay * 2;
    _positionRetry = Timer(delay, () {
      if (!_disposed && !_paused) _initLocation(request: false);
    });
  }

  void _onPosition(GeoPoint point) {
    _position = point;
    _positionRetryDelay = _minRetryDelay;
    final declinationPoint = _declinationPoint;
    if (declinationPoint == null ||
        distanceMeters(declinationPoint.lat, declinationPoint.lon, point.lat, point.lon) > 20000) {
      _declinationPoint = point;
      headingSource.updateLocation(point).catchError((Object _) {});
    }
    _rerank();
    if (!_useCache(point)) _maybeSearch();
    _notify();
  }

  Future<({String categoryId, DateTime at, SearchResult result})?> _loadCache() async {
    try {
      final text = await settings.loadLastSearch();
      if (text == null) return null;
      final json = jsonDecode(text);
      if (json is! Map) return null;
      final result = SearchResult.fromJson(json['result']);
      final categoryId = json['category'];
      final at = json['at'];
      if (result == null || categoryId is! String || at is! int) return null;
      return (categoryId: categoryId, at: DateTime.fromMillisecondsSinceEpoch(at), result: result);
    } catch (_) {
      return null;
    }
  }

  /// Zeigt beim ersten Fix das gespeicherte Ergebnis, wenn es passt, und sucht
  /// trotzdem frisch (die Nadel steht dann schon, während geladen wird).
  bool _useCache(GeoPoint p) {
    final cached = _cached;
    if (cached == null || _result != null || _phase == SearchPhase.searching) return false;
    _cached = null; // nur einmal pro Start
    final age = _now().difference(cached.at);
    final r = cached.result;
    if (cached.categoryId != _category.id ||
        age > maxCacheAge ||
        age.isNegative ||
        r.places.isEmpty ||
        distanceMeters(r.lat, r.lon, p.lat, p.lon) > r.radius * 0.5) {
      return false;
    }
    _result = r;
    _phase = SearchPhase.done;
    _rerank();
    unawaited(_search(p));
    return true;
  }

  void _saveCache(SearchResult result) {
    final text = jsonEncode({
      'category': _category.id,
      'at': _now().millisecondsSinceEpoch,
      'result': result.toJson(),
    });
    settings.saveLastSearch(text).catchError((Object _) {});
  }

  void _rerank() {
    final result = _result;
    final p = _position;
    if (result == null || p == null) {
      _ranked = const [];
      return;
    }
    final previousId = _selected == 0 ? null : target?.place.id;
    _ranked = rankPlaces(result.places, p.lat, p.lon);
    if (previousId != null) {
      // Ein bewusst gewähltes Ziel behalten, auch wenn sich die Reihenfolge ändert.
      final index = _ranked.indexWhere((r) => r.place.id == previousId);
      _selected = index >= 0 && index < maxTargets ? index : 0;
    }
  }

  void _maybeSearch() {
    final p = _position;
    if (p == null || _phase == SearchPhase.searching) return;
    final last = _lastSearchAt;
    final elapsed = last == null ? null : _now().difference(last);
    final result = _result;

    if (_phase == SearchPhase.error) {
      // Kein automatisches Dauerfeuer ohne Netz: frühestens nach 30 s, und nur bei Bewegung.
      if (elapsed == null || elapsed > _errorRetryDelay) unawaited(_search(p));
      return;
    }
    if (result == null) {
      unawaited(_search(p));
      return;
    }
    final stale = needsRefetch(
      result: result,
      lat: p.lat,
      lon: p.lon,
      nearestDistance: _ranked.isEmpty ? null : _ranked.first.distance,
    );
    if (!stale) return;
    final from = _lastSearchPoint;
    final moved = from == null ? double.infinity : distanceMeters(from.lat, from.lon, p.lat, p.lon);
    if (elapsed == null || elapsed >= _refetchThrottle || moved > result.radius) {
      // Weit weg vom letzten Suchort (z. B. alte Position beim Start): sofort.
      unawaited(_search(p));
    } else {
      // Gedrosselt – aber nicht vergessen, sonst bleibt ein falsches Ziel stehen,
      // wenn man stillsteht und keine neuen GPS-Punkte kommen.
      _searchRecheck?.cancel();
      _searchRecheck = Timer(_refetchThrottle - elapsed, () {
        if (!_disposed && !_paused) _maybeSearch();
      });
    }
  }

  Future<void> _search(GeoPoint p) async {
    _searchRecheck?.cancel();
    final generation = ++_generation;
    _phase = SearchPhase.searching;
    _errorMessage = null;
    _lastSearchAt = _now();
    _lastSearchPoint = p;
    _notify();
    try {
      final result = await placeSearch.searchNearest(
        _category,
        p.lat,
        p.lon,
        isCancelled: () => _disposed || generation != _generation,
      );
      if (_disposed || generation != _generation) return;
      _result = result;
      _phase = SearchPhase.done;
      _rerank();
      if (result.places.isNotEmpty) _saveCache(result);
      // Während der Suche kann sich die Position geändert haben.
      _maybeSearch();
    } on SearchCancelled {
      return;
    } catch (error) {
      if (_disposed || generation != _generation) return;
      _phase = SearchPhase.error;
      _errorMessage = error is OverpassException
          ? 'Kein Netz? Kartendienst nicht erreichbar.'
          : 'Suche fehlgeschlagen.';
    }
    _notify();
  }

  // endregion
}
