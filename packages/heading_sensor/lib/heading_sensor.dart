/// Kompass-Richtung des Geräts als Stream.
///
/// Android: fusionierter Rotation-Vector-Sensor (Fallback: Beschleunigung +
/// Magnetometer), Missweisung über `GeomagneticField` korrigiert, sobald
/// [HeadingSensor.updateLocation] aufgerufen wurde.
///
/// iOS: `CLLocationManager`-Heading; rechtweisend Nord, sobald die App
/// Standortzugriff hat.
library;

import 'dart:async';

import 'package:flutter/services.dart';

/// Eine Messung der Geräterichtung.
class HeadingReading {
  const HeadingReading({required this.heading, this.accuracy, this.isTrueNorth = false});

  /// Aus der Plattform-Nachricht lesen. Fehlende oder kaputte Werte werden
  /// abgefangen, statt die App abstürzen zu lassen.
  factory HeadingReading.fromMap(Map<Object?, Object?> map) {
    final heading = (map['heading'] as num?)?.toDouble() ?? 0;
    final accuracy = (map['accuracy'] as num?)?.toDouble();
    return HeadingReading(
      heading: ((heading % 360) + 360) % 360,
      accuracy: accuracy == null || accuracy < 0 ? null : accuracy,
      isTrueNorth: map['trueNorth'] == true,
    );
  }

  /// Grad im Uhrzeigersinn ab Nord (0 ≤ heading < 360) – die Richtung, in die
  /// das Handy zeigt.
  final double heading;

  /// Geschätzter Fehler in Grad, `null` wenn unbekannt.
  final double? accuracy;

  /// `true`, wenn [heading] auf geografisch Nord bezogen ist (statt magnetisch).
  final bool isTrueNorth;

  @override
  String toString() =>
      'HeadingReading(${heading.toStringAsFixed(1)}°, ±$accuracy, true=$isTrueNorth)';
}

/// Zugriff auf den Kompass-Sensor.
class HeadingSensor {
  HeadingSensor._();

  static const EventChannel _events = EventChannel('de.schluckspecht/heading/events');
  static const MethodChannel _methods = MethodChannel('de.schluckspecht/heading/methods');

  static Stream<HeadingReading>? _readings;

  /// Laufende Richtungsmessungen. Der Sensor läuft nur, solange jemand zuhört.
  static Stream<HeadingReading> get readings => _readings ??= _events
      .receiveBroadcastStream()
      .where((event) => event is Map)
      .map((event) => HeadingReading.fromMap(event as Map<Object?, Object?>));

  /// Ob das Gerät überhaupt einen Kompass hat.
  static Future<bool> isAvailable() async {
    try {
      return await _methods.invokeMethod<bool>('isAvailable') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Teilt der Plattform den Standort mit, damit magnetisch Nord in
  /// geografisch Nord umgerechnet werden kann (nur Android nötig).
  /// Gibt die Missweisung in Grad zurück, falls bekannt.
  static Future<double?> updateLocation({
    required double latitude,
    required double longitude,
    double altitude = 0,
  }) async {
    try {
      final result = await _methods.invokeMethod<num>('updateLocation', {
        'latitude': latitude,
        'longitude': longitude,
        'altitude': altitude,
      });
      return result?.toDouble();
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
