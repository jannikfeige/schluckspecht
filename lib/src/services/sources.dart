import 'dart:async';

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
}

/// Standort über das geolocator-Plugin.
class GeolocatorLocationSource implements LocationSource {
  const GeolocatorLocationSource();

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
  Future<GeoPoint?> lastKnown() async {
    try {
      final position = await Geolocator.getLastKnownPosition();
      return position == null ? null : _toPoint(position);
    } catch (_) {
      return null; // z. B. im Web nicht unterstützt
    }
  }

  @override
  Stream<GeoPoint> positions() => Geolocator.getPositionStream(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, distanceFilter: 3),
  ).map(_toPoint);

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
  PrefsSettingsStore({SharedPreferencesAsync? prefs}) : _prefs = prefs ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _prefs;

  static const _categoryKey = 'category';
  static const _unitKey = 'unit';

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
}
