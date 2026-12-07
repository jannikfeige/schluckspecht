import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:schluckspecht/src/compass_controller.dart';
import 'package:schluckspecht/src/geo.dart';
import 'package:schluckspecht/src/models/category.dart';
import 'package:schluckspecht/src/services/overpass.dart';
import 'package:schluckspecht/src/services/sources.dart';

import 'fakes.dart';

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  test('Start: Einstellungen laden, suchen, nächstes Ziel wählen', () async {
    final location = FakeLocationSource();
    final heading = FakeHeadingSource();
    final settings = MemorySettingsStore(categoryId: 'wine', unit: DistanceUnit.imperial);
    final c = buildController(location: location, heading: heading, settings: settings);

    await c.start();
    expect(c.category.id, 'wine');
    expect(c.unit, DistanceUnit.imperial);
    expect(c.locationStatus, LocationStatus.granted);

    location.emit(0, 0);
    await settle();
    await settle();
    expect(c.phase, SearchPhase.done);
    expect(c.target!.place.id, 'a');
    expect(c.target!.distance, closeTo(120, 1));
    expect(heading.locations, hasLength(1), reason: 'Missweisung einmal setzen');

    heading.emit(80);
    await settle();
    expect(c.relativeBearing, closeTo(10, 0.5)); // Ziel liegt bei 90°
    c.dispose();
  });

  test('Kategorie wechseln: neu suchen, Auswahl und Aufdecken zurücksetzen', () async {
    final location = FakeLocationSource();
    final search = FakePlaceSearch((c, lat, lon) async => resultOf([placeAt(c.id, 0, 50)]));
    final settings = MemorySettingsStore();
    final c = buildController(location: location, search: search, settings: settings);
    await c.start();
    location.emit(0, 0);
    await settle();
    c.reveal();
    expect(c.revealed, isTrue);

    await c.setCategory(categoryById('bar'));
    expect(search.calls, ['any', 'bar']);
    expect(c.revealed, isFalse);
    expect(c.target!.place.id, 'bar');
    expect(settings.categoryId, 'bar');

    await c.cycleCategory(1);
    expect(c.category.id, kCategories.first.id, reason: 'nach der letzten wieder die erste');
    await c.cycleCategory(-1);
    expect(c.category.id, 'bar');
    c.dispose();
  });

  test('veraltete Suchergebnisse nach Kategoriewechsel werden verworfen', () async {
    final location = FakeLocationSource();
    final slow = Completer<SearchResult>();
    final search = FakePlaceSearch((c, lat, lon) {
      if (c.id == 'any') return slow.future;
      return Future.value(resultOf([placeAt('fresh', 0, 10)]));
    });
    final c = buildController(location: location, search: search);
    await c.start();
    location.emit(0, 0);
    await settle();
    expect(c.phase, SearchPhase.searching);

    await c.setCategory(categoryById('wine'));
    slow.complete(resultOf([placeAt('stale', 0, 5)]));
    await settle();
    expect(c.target!.place.id, 'fresh');
    c.dispose();
  });

  test('Nächster blättert durch und behält die Wahl beim Gehen', () async {
    final location = FakeLocationSource();
    final search = FakePlaceSearch(
      (c, lat, lon) async => resultOf([
        placeAt('a', 0, 100),
        placeAt('b', 0, 200),
        placeAt('c', 0, 300),
      ], radius: 5000),
    );
    final c = buildController(location: location, search: search);
    await c.start();
    location.emit(0, 0);
    await settle();
    expect(c.targetCount, 3);
    c.nextTarget();
    expect(c.target!.place.id, 'b');

    // 180 m nach Osten: jetzt ist „b“ am nächsten, die Wahl bleibt aber bei „b“.
    location.emit(0, 180 / 111195);
    await settle();
    expect(c.target!.place.id, 'b');
    expect(c.selectedIndex, 0);

    c.nextTarget();
    c.nextTarget();
    c.nextTarget();
    expect(c.target!.place.id, 'b', reason: 'einmal rundherum');
    c.dispose();
  });

  test('Fehler → Fehlerzustand, retry sucht erneut', () async {
    final location = FakeLocationSource();
    var fail = true;
    final search = FakePlaceSearch((c, lat, lon) async {
      if (fail) throw const OverpassException('down');
      return resultOf([placeAt('a', 0, 10)]);
    });
    final c = buildController(location: location, search: search);
    await c.start();
    location.emit(0, 0);
    await settle();
    expect(c.phase, SearchPhase.error);
    expect(c.errorMessage, contains('nicht erreichbar'));

    fail = false;
    await c.retry();
    expect(c.phase, SearchPhase.done);
    expect(c.target, isNotNull);
    c.dispose();
  });

  test('nach Fehler wird bei Bewegung erst nach 30 s automatisch neu gesucht', () async {
    final location = FakeLocationSource();
    var now = DateTime(2026, 12, 7, 22);
    final search = FakePlaceSearch((c, lat, lon) async => throw const OverpassException('x'));
    final c = buildController(location: location, search: search, clock: () => now);
    await c.start();
    location.emit(0, 0);
    await settle();
    expect(search.calls, hasLength(1));

    now = now.add(const Duration(seconds: 10));
    location.emit(0, 0.0001);
    await settle();
    expect(search.calls, hasLength(1));

    now = now.add(const Duration(seconds: 31));
    location.emit(0, 0.0002);
    await settle();
    expect(search.calls, hasLength(2));
    c.dispose();
  });

  test('beim Gehen nur neu suchen, wenn ein näherer unbekannter Ort möglich ist', () async {
    final location = FakeLocationSource();
    var now = DateTime(2026, 12, 7, 22);
    final search = FakePlaceSearch((c, lat, lon) async => resultOf([placeAt('a', 0, 900)]));
    final c = buildController(location: location, search: search, clock: () => now);
    await c.start();
    location.emit(0, 0);
    await settle();
    expect(search.calls, hasLength(1));

    now = now.add(const Duration(minutes: 1));
    location.emit(100 / 111195, 0); // 100 m: 900 m < 1500 − 100
    await settle();
    expect(search.calls, hasLength(1));

    location.emit(-800 / 111195, 0); // weg vom Ziel: Abstand ~1204 m > 1500 − 800
    await settle();
    expect(search.calls, hasLength(2));
    c.dispose();
  });

  test('Standort abgelehnt → Status, erneute Anfrage', () async {
    final location = FakeLocationSource(
      status: LocationStatus.denied,
      afterRequest: LocationStatus.denied,
    );
    final c = buildController(location: location);
    await c.start();
    expect(c.locationStatus, LocationStatus.denied);
    expect(location.requests, 1);

    location.afterRequest = LocationStatus.granted;
    await c.requestLocation();
    expect(c.locationStatus, LocationStatus.granted);
    c.dispose();
  });

  test('kein Kompass → compassAvailable false, Nadel relativ zu Nord', () async {
    final location = FakeLocationSource();
    final c = buildController(location: location, heading: FakeHeadingSource(available: false));
    await c.start();
    await settle();
    expect(c.compassAvailable, isFalse);
    location.emit(0, 0);
    await settle();
    expect(c.relativeBearing, closeTo(90, 0.5));
    c.dispose();
  });

  test('Kalibrierungshinweis ab 30° Ungenauigkeit', () async {
    final heading = FakeHeadingSource();
    final c = buildController(heading: heading);
    await c.start();
    heading.emit(10, accuracy: 15);
    await settle();
    expect(c.needsCalibration, isFalse);
    heading.emit(10, accuracy: 45);
    await settle();
    expect(c.needsCalibration, isTrue);
    c.dispose();
  });

  test('Pause stoppt Updates, Resume prüft Berechtigung neu', () async {
    final location = FakeLocationSource();
    final heading = FakeHeadingSource();
    final c = buildController(location: location, heading: heading);
    await c.start();
    location.emit(0, 0);
    await settle();
    expect(location.positionsController.hasListener, isTrue);
    expect(heading.controller.hasListener, isTrue);

    c.pause();
    expect(location.positionsController.hasListener, isFalse);
    expect(heading.controller.hasListener, isFalse);

    location.status = LocationStatus.deniedForever;
    await c.resume();
    expect(c.locationStatus, LocationStatus.deniedForever);
    expect(heading.controller.hasListener, isTrue);
    c.dispose();
  });

  test('Einheit umschalten wird gespeichert', () async {
    final settings = MemorySettingsStore();
    final c = buildController(settings: settings);
    await c.start();
    c.toggleUnit();
    expect(c.unit, DistanceUnit.imperial);
    expect(settings.unit, DistanceUnit.imperial);
    c.dispose();
  });
}
