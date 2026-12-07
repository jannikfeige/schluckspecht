import 'dart:async';

import 'package:fake_async/fake_async.dart';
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

  test('Position springt während der Suche weit weg → danach sofort neu suchen', () async {
    final location = FakeLocationSource();
    final first = Completer<SearchResult>();
    final search = FakePlaceSearch((c, lat, lon) {
      if (first.isCompleted) {
        return Future.value(
          SearchResult(places: [placeAt('neu', 3000, 0)], radius: 1500, lat: lat, lon: lon),
        );
      }
      return first.future;
    });
    final c = buildController(location: location, search: search);
    await c.start();
    location.emit(0, 0); // z. B. alte gespeicherte Position
    await settle();
    expect(search.calls, hasLength(1));

    location.emit(3000 / 111195, 0); // echter Fix, 3 km weiter
    await settle();
    expect(search.calls, hasLength(1), reason: 'Suche läuft noch');

    first.complete(resultOf([placeAt('alt', 0, 100)]));
    await settle();
    await settle();
    expect(search.calls, hasLength(2));
    expect(c.target!.place.id, 'neu');
    c.dispose();
  });

  test('gedrosselte Neusuche wird nachgeholt, auch ohne neue GPS-Punkte', () {
    fakeAsync((async) {
      final location = FakeLocationSource();
      final start = DateTime(2026, 12, 7, 22);
      final search = FakePlaceSearch((c, lat, lon) async => resultOf([placeAt('a', 0, 900)]));
      final c = buildController(
        location: location,
        search: search,
        clock: () => start.add(async.elapsed),
      );
      c.start();
      async.flushMicrotasks();
      location.emit(0, 0);
      async.flushMicrotasks();
      expect(search.calls, hasLength(1));

      async.elapse(const Duration(seconds: 5));
      location.emit(-800 / 111195, 0); // Ziel jetzt ~1204 m weg > 1500 − 800
      async.flushMicrotasks();
      expect(search.calls, hasLength(1), reason: 'erst nach 15 s');

      async.elapse(const Duration(seconds: 11));
      expect(search.calls, hasLength(2), reason: 'Timer holt die Suche nach');
      c.dispose();
    });
  });

  test('Standortfehler: erneuter Versuch mit wachsendem Abstand', () {
    fakeAsync((async) {
      final location = FakeLocationSource();
      final c = buildController(location: location);
      c.start();
      async.flushMicrotasks();
      expect(location.positionsCalls, 1);

      location.positionsController.addError(Exception('aus'));
      async.elapse(const Duration(milliseconds: 2900));
      expect(location.positionsCalls, 1);
      async.elapse(const Duration(milliseconds: 200));
      expect(location.positionsCalls, 2, reason: 'nach 3 s');

      location.positionsController.addError(Exception('aus'));
      async.elapse(const Duration(seconds: 5));
      expect(location.positionsCalls, 2);
      async.elapse(const Duration(seconds: 1, milliseconds: 100));
      expect(location.positionsCalls, 3, reason: 'dann nach 6 s');

      location.emit(0, 0); // Erfolg setzt den Abstand zurück
      async.flushMicrotasks();
      location.positionsController.addError(Exception('aus'));
      async.elapse(const Duration(seconds: 3, milliseconds: 100));
      expect(location.positionsCalls, 4);
      c.dispose();
    });
  });

  test('ungefährer Standort → Warnung, Einstellungen öffnen', () async {
    final location = FakeLocationSource()..precise = false;
    final c = buildController(location: location);
    await c.start();
    expect(c.approximateLocation, isTrue);
    await c.fixApproximateLocation();
    expect(location.appSettingsOpened, 1);
    c.dispose();

    final precise = FakeLocationSource();
    final d = buildController(location: precise);
    await d.start();
    precise.emit(0, 0, accuracy: 20);
    await settle();
    expect(d.approximateLocation, isFalse);
    precise.emit(0, 0, accuracy: 2000);
    await settle();
    expect(d.approximateLocation, isTrue, reason: 'GPS extrem ungenau');
    d.dispose();
  });

  test('Kategoriewechsel bricht die laufende Suche ab', () async {
    final location = FakeLocationSource();
    final slow = Completer<SearchResult>();
    final search = FakePlaceSearch((c, lat, lon) {
      if (c.id == 'any') return slow.future;
      return Future.value(resultOf([placeAt('x', 0, 10)]));
    });
    final c = buildController(location: location, search: search);
    await c.start();
    location.emit(0, 0);
    await settle();
    final isCancelled = search.cancelChecks.first!;
    expect(isCancelled(), isFalse);

    await c.setCategory(categoryById('bar'));
    expect(isCancelled(), isTrue);
    slow.completeError(const SearchCancelled());
    await settle();
    expect(c.phase, SearchPhase.done, reason: 'Abbruch ist kein Fehler');
    expect(c.target!.place.id, 'x');
    c.dispose();
  });

  test('Hintergrund-Aktualisierung lässt das Ziel stehen', () async {
    final location = FakeLocationSource();
    var now = DateTime(2026, 12, 7, 22);
    Completer<SearchResult>? pending;
    final search = FakePlaceSearch((c, lat, lon) {
      if (pending == null) return Future.value(resultOf([placeAt('a', 0, 900)]));
      return pending.future;
    });
    final c = buildController(location: location, search: search, clock: () => now);
    await c.start();
    location.emit(0, 0);
    await settle();
    expect(c.target, isNotNull);

    pending = Completer();
    now = now.add(const Duration(minutes: 1));
    location.emit(-800 / 111195, 0);
    await settle();
    expect(c.phase, SearchPhase.searching);
    expect(c.refreshing, isTrue);
    expect(c.searchingWithoutTarget, isFalse);
    expect(c.target, isNotNull);
    pending.complete(resultOf([placeAt('b', 0, 100)]));
    await settle();
    c.dispose();
  });

  group('gespeichertes Ergebnis', () {
    Future<(CompassController, FakePlaceSearch, Completer<SearchResult>)> restart(
      MemorySettingsStore settings, {
      required DateTime now,
      double lat = 0,
    }) async {
      final location = FakeLocationSource();
      final pending = Completer<SearchResult>();
      final search = FakePlaceSearch((c, la, lo) => pending.future);
      final c = buildController(
        location: location,
        search: search,
        settings: settings,
        clock: () => now,
      );
      await c.start();
      location.emit(lat, 0);
      await settle();
      return (c, search, pending);
    }

    test(
      'wird gespeichert und beim nächsten Start sofort gezeigt, frisch gesucht wird trotzdem',
      () async {
        final settings = MemorySettingsStore();
        final now = DateTime(2026, 12, 7, 22);
        final location = FakeLocationSource();
        final first = buildController(location: location, settings: settings, clock: () => now);
        await first.start();
        location.emit(0, 0);
        await settle();
        expect(settings.lastSearch, isNotNull);
        first.dispose();

        final (c, search, pending) = await restart(
          settings,
          now: now.add(const Duration(hours: 2)),
        );
        expect(c.target!.place.id, 'a', reason: 'sofort aus dem Speicher');
        expect(c.refreshing, isTrue);
        expect(search.calls, hasLength(1), reason: 'trotzdem frisch suchen');
        pending.complete(resultOf([placeAt('neu', 0, 50)]));
        await settle();
        expect(c.target!.place.id, 'neu');
        c.dispose();
      },
    );

    test('nicht benutzt: zu alt, woanders oder andere Kategorie', () async {
      final now = DateTime(2026, 12, 7, 22);
      Future<MemorySettingsStore> saved() async {
        final settings = MemorySettingsStore();
        final location = FakeLocationSource();
        final c = buildController(location: location, settings: settings, clock: () => now);
        await c.start();
        location.emit(0, 0);
        await settle();
        c.dispose();
        return settings;
      }

      final (old, _, _) = await restart(await saved(), now: now.add(const Duration(hours: 13)));
      expect(old.target, isNull);
      old.dispose();

      final (far, _, _) = await restart(await saved(), now: now, lat: 2000 / 111195);
      expect(far.target, isNull, reason: '2 km weg bei 1,5 km Radius');
      far.dispose();

      final other = await saved();
      other.categoryId = 'bar';
      final (bar, _, _) = await restart(other, now: now);
      expect(bar.target, isNull);
      bar.dispose();
    });

    test('kaputter Speicher stört nicht', () async {
      final settings = MemorySettingsStore()..lastSearch = '{kaputt';
      final (c, search, _) = await restart(settings, now: DateTime(2026, 12, 7));
      expect(c.target, isNull);
      expect(search.calls, hasLength(1));
      c.dispose();
    });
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
