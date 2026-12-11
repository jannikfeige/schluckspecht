import 'package:flutter_test/flutter_test.dart';
import 'package:schluckspecht/src/tracker/calc.dart';
import 'package:schluckspecht/src/tracker/drinks.dart';
import 'package:schluckspecht/src/tracker/tracker_controller.dart';
import 'package:schluckspecht/src/tracker/tracker_model.dart';

const profile = TrackerProfile(sex: Sex.male, weight: 80, height: 180, age: 30, limit: 0.5);

void main() {
  late DateTime now;
  late MemoryTrackerStorage storage;
  TrackerController make() => TrackerController(storage: storage, clock: () => now);

  setUp(() {
    now = DateTime(2026, 12, 11, 20);
    storage = MemoryTrackerStorage();
  });

  test('ohne Profil gibt es keinen Stand; mit Profil startet bei 0', () async {
    final c = make();
    await c.load();
    expect(c.profile, isNull);
    expect(c.compute(), isNull);
    c.saveProfile(profile);
    final s = c.compute()!;
    expect(s.bac, 0);
    expect(s.alcoholic, isEmpty);
    expect(s.level, Level.ok);
  });

  test('Getränke eintragen, Wasser-Erinnerung, Warnung und Limit je einmal', () async {
    final c = make()..saveProfile(profile);
    await c.load();
    final beer = findDrink('beer');
    expect(c.add(c.draft(beer, alreadyDone: true, durationMin: 30)), isNull);
    expect(c.compute()!.sinceWater, 1);
    c.add(c.draft(beer, alreadyDone: true, durationMin: 30));
    expect(c.compute()!.sinceWater, 2);
    c.add(c.draftWater());
    expect(c.compute()!.sinceWater, 0);

    // Viel Schnaps auf einmal: erst Warnung, beim nächsten Mal Limit.
    now = now.add(const Duration(minutes: 40));
    final shot = findDrink('shot');
    LimitAlert? first;
    for (var i = 0; i < 6 && first == null; i++) {
      first = c.add(c.draft(shot, alreadyDone: true, durationMin: 5));
      now = now.add(const Duration(minutes: 10));
    }
    expect(first, isNotNull);
    LimitAlert? over = first!.level == Level.over ? first : null;
    for (var i = 0; i < 10 && over == null; i++) {
      final a = c.add(c.draft(shot, alreadyDone: true, durationMin: 5));
      if (a?.level == Level.over) over = a;
      now = now.add(const Duration(minutes: 10));
    }
    expect(over, isNotNull);
    expect(c.checkAlerts(), isNull, reason: 'nicht doppelt melden');
  });

  test('wird gespeichert und nach 12 h ohne Getränk archiviert', () async {
    final c = make()..saveProfile(profile);
    await c.load();
    c.add(c.draft(findDrink('wine'), alreadyDone: true, durationMin: 30));
    c.add(c.draftWater());
    await Future<void>.delayed(Duration.zero);
    expect(storage.data, contains('Wein'));

    now = now.add(const Duration(hours: 13));
    final again = make();
    await again.load();
    expect(again.evening!.drinks, isEmpty);
    expect(again.archive, hasLength(1));
    expect(again.archive.single.drinks, 1);
    expect(again.archive.single.water, 1);
    expect(again.archive.single.peak, greaterThan(0));
  });

  test('Abend beenden und Getränk löschen', () async {
    final c = make()..saveProfile(profile);
    await c.load();
    final e = c.draft(findDrink('sekt'), alreadyDone: false, durationMin: 15);
    c.add(e);
    c.remove(e.id);
    expect(c.evening!.drinks, isEmpty);
    c.add(c.draft(findDrink('beer'), alreadyDone: true, durationMin: 30));
    now = now.add(const Duration(minutes: 40));
    c.endEvening();
    expect(c.evening!.drinks, isEmpty);
    expect(c.archive.single.peak, greaterThan(0.1));
  });

  test('eigene Menge: Größe in ml statt Katalog', () async {
    final c = make()..saveProfile(profile);
    final e = c.draft(findDrink('beer'), alreadyDone: true, durationMin: 30, ml: 400, abv: 7.5);
    expect(e.size, '400 ml');
    expect(c.previewPeak(e)!.bac, greaterThan(0));
    expect(c.previewPeak(c.draftWater()), isNull);
  });

  test('kaputte Daten führen zu frischem Start', () async {
    storage.data = '{nope';
    final c = make();
    await c.load();
    expect(c.loaded, isTrue);
    expect(c.profile, isNull);
  });
}
