import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:heading_sensor/heading_sensor.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../geo.dart';

/// Ein Standort.
class GeoPoint {
  const GeoPoint(this.lat, this.lon, {this.accuracy, this.altitude = 0});

  final double lat;
  final double lon;

  /// Genauigkeit in Metern, falls bekannt.
  final double? accuracy;
  final double altitude;

  @override
  String toString() => 'GeoPoint($lat, $lon ±$accuracy)';
}

enum LocationStatus {
  /// Alles gut, Standort darf genutzt werden.
  granted,

  /// Ortungsdienste des Geräts sind aus.
  serviceDisabled,

  /// Zugriff abgelehnt, kann aber erneut angefragt werden.
  denied,

  /// Dauerhaft abgelehnt – nur über die Einstellungen änderbar.
  deniedForever,
}

/// Quelle für Standortdaten.
abstract interface class LocationSource {
  Future<LocationStatus> checkPermission({required bool request});

  /// `false`, wenn nur der ungefähre Standort erlaubt ist (Android 12+ „Ungefähr“,
  /// iOS „Genauer Standort“ aus).
  Future<bool> isPrecise();
  Future<GeoPoint?> lastKnown();
  Stream<GeoPoint> positions();
  Future<void> openAppSettings();
  Future<void> openLocationSettings();
}

/// Quelle für die Kompass-Richtung.
abstract interface class HeadingSource {
  Future<bool> isAvailable();
  Stream<HeadingReading> readings();
  Future<void> updateLocation(GeoPoint point);
}

/// Gespeicherte Einstellungen.
abstract interface class SettingsStore {
  Future<String?> loadCategoryId();
  Future<void> saveCategoryId(String id);
  Future<DistanceUnit?> loadUnit();
  Future<void> saveUnit(DistanceUnit unit);

  /// Letztes Suchergebnis als JSON-Text, damit die App beim Öffnen sofort etwas zeigt.
  Future<String?> loadLastSearch();
  Future<void> saveLastSearch(String json);
}

/// Standort über das geolocator-Plugin.
class GeolocatorLocationSource implements LocationSource {
  GeolocatorLocationSource();

  /// Android: statt Google Play Services den System-LocationManager nehmen. Wird
  /// eingeschaltet, wenn der Nutzer den Dialog „Google-Standortgenauigkeit“
  /// abgelehnt hat – sonst käme der bei jedem neuen Abo wieder.
  bool _useLocationManager = false;

  /// Ältere „letzte bekannte“ Positionen werden ignoriert.
  static const Duration maxLastKnownAge = Duration(minutes: 30);

  static bool get _isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get _isApple =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  Future<LocationStatus> checkPermission({required bool request}) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return LocationStatus.serviceDisabled;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied && request) {
      permission = await Geolocator.requestPermission();
    }
    switch (permission) {
      case LocationPermission.always:
      case LocationPermission.whileInUse:
        return LocationStatus.granted;
      case LocationPermission.deniedForever:
        return LocationStatus.deniedForever;
      case LocationPermission.denied:
      case LocationPermission.unableToDetermine:
        return LocationStatus.denied;
    }
  }

  @override
  Future<bool> isPrecise() async {
    try {
      return await Geolocator.getLocationAccuracy() != LocationAccuracyStatus.reduced;
    } catch (_) {
      return true; // z. B. im Web nicht unterstützt
    }
  }

  @override
  Future<GeoPoint?> lastKnown() async {
    try {
      final position = await Geolocator.getLastKnownPosition();
      if (position == null) return null;
      if (DateTime.now().difference(position.timestamp) > maxLastKnownAge) return null;
      return _toPoint(position);
    } catch (_) {
      return null; // z. B. im Web nicht unterstützt
    }
  }

  LocationSettings _settings() {
    if (_isAndroid) {
      return AndroidSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 3,
        intervalDuration: const Duration(seconds: 2),
        forceLocationManager: _useLocationManager,
      );
    }
    if (_isApple) {
      return AppleSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 3,
        activityType: ActivityType.fitness,
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: false,
      );
    }
    return const LocationSettings(accuracy: LocationAccuracy.best, distanceFilter: 3);
  }

  @override
  Stream<GeoPoint> positions() {
    late final StreamController<GeoPoint> controller;
    StreamSubscription<Position>? subscription;

    void subscribe() {
      subscription = Geolocator.getPositionStream(locationSettings: _settings()).listen(
        (position) => controller.add(_toPoint(position)),
        onError: (Object error, StackTrace stack) async {
          if (error is LocationServiceDisabledException && _isAndroid && !_useLocationManager) {
            // Ortung ist an, aber der Play-Services-Dialog wurde abgelehnt:
            // ohne Play Services weitermachen.
            await subscription?.cancel();
            if (!controller.isClosed && await Geolocator.isLocationServiceEnabled()) {
              _useLocationManager = true;
              if (!controller.isClosed) subscribe();
              return;
            }
          }
          if (!controller.isClosed) controller.addError(error, stack);
        },
      );
    }

    controller = StreamController<GeoPoint>(
      onListen: subscribe,
      onCancel: () => subscription?.cancel(),
    );
    return controller.stream;
  }

  static GeoPoint _toPoint(Position p) =>
      GeoPoint(p.latitude, p.longitude, accuracy: p.accuracy, altitude: p.altitude);

  @override
  Future<void> openAppSettings() => Geolocator.openAppSettings();

  @override
  Future<void> openLocationSettings() => Geolocator.openLocationSettings();
}

/// Kompass über das eigene heading_sensor-Plugin.
class SensorHeadingSource implements HeadingSource {
  const SensorHeadingSource();

  @override
  Future<bool> isAvailable() => HeadingSensor.isAvailable();

  @override
  Stream<HeadingReading> readings() => HeadingSensor.readings;

  @override
  Future<void> updateLocation(GeoPoint point) => HeadingSensor.updateLocation(
    latitude: point.lat,
    longitude: point.lon,
    altitude: point.altitude,
  );
}

/// Einstellungen über shared_preferences.
class PrefsSettingsStore implements SettingsStore {
  PrefsSettingsStore({SharedPreferencesAsync? prefs}) : _injected = prefs;

  final SharedPreferencesAsync? _injected;
  SharedPreferencesAsync? _lazy;

  // Erst beim Zugriff anlegen: wirft ohne Plattform-Plugin (Tests).
  SharedPreferencesAsync get _prefs => _injected ?? (_lazy ??= SharedPreferencesAsync());

  static const _categoryKey = 'category';
  static const _unitKey = 'unit';
  static const _lastSearchKey = 'lastSearch';

  @override
  Future<String?> loadLastSearch() async {
    try {
      return await _prefs.getString(_lastSearchKey);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveLastSearch(String json) async {
    try {
      await _prefs.setString(_lastSearchKey, json);
    } catch (_) {}
  }

  @override
  Future<String?> loadCategoryId() async {
    try {
      return await _prefs.getString(_categoryKey);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveCategoryId(String id) async {
    try {
      await _prefs.setString(_categoryKey, id);
    } catch (_) {}
  }

  @override
  Future<DistanceUnit?> loadUnit() async {
    try {
      final name = await _prefs.getString(_unitKey);
      return DistanceUnit.values.where((u) => u.name == name).firstOrNull;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveUnit(DistanceUnit unit) async {
    try {
      await _prefs.setString(_unitKey, unit.name);
    } catch (_) {}
  }
}

/// Einstellungen nur im Speicher (Tests, Demo).
class MemorySettingsStore implements SettingsStore {
  MemorySettingsStore({this.categoryId, this.unit});

  String? categoryId;
  DistanceUnit? unit;

  @override
  Future<String?> loadCategoryId() async => categoryId;

  @override
  Future<void> saveCategoryId(String id) async => categoryId = id;

  @override
  Future<DistanceUnit?> loadUnit() async => unit;

  @override
  Future<void> saveUnit(DistanceUnit value) async => unit = value;

  String? lastSearch;

  @override
  Future<String?> loadLastSearch() async => lastSearch;

  @override
  Future<void> saveLastSearch(String json) async => lastSearch = json;
}
