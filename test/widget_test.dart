import 'package:flutter_test/flutter_test.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:schluckspecht/src/app.dart';
import 'package:schluckspecht/src/party/party_controller.dart';
import 'package:schluckspecht/src/tracker/tracker_controller.dart';
import 'package:schluckspecht/src/tracker/tracker_model.dart';
import 'package:schluckspecht/src/ui/compass_dial.dart';
import 'package:schluckspecht/src/services/sources.dart';

import 'fakes.dart';

/// Ein paar Frames weiterlaufen lassen (pumpAndSettle geht nicht, weil die
/// Statusanzeige während der Suche endlos pulsiert).
Future<void> frames(WidgetTester tester, [int count = 12]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  Future<(FakeLocationSource, FakeHeadingSource)> pumpApp(
    WidgetTester tester, {
    FakeLocationSource? location,
    Size size = const Size(393, 852),
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final loc = location ?? FakeLocationSource();
    final heading = FakeHeadingSource();
    final controller = buildController(location: loc, heading: heading);
    addTearDown(controller.dispose);
    final tracker = TrackerController(storage: MemoryTrackerStorage());
    final party = PartyController(api: FakePartyApi(), store: MemoryPartyLocalStore());
    addTearDown(tracker.dispose);
    addTearDown(party.dispose);
    await tester.pumpWidget(
      SchluckspechtApp(
        controller: controller,
        tracker: tracker,
        party: party,
        reports: FakeShopReportsApi(),
        areaSearch: FakeAreaSearch(),
      ),
    );
    await tester.pump();
    return (loc, heading);
  }

  testWidgets('zeigt Entfernung, Peilung und versteckt den Namen', (tester) async {
    final (location, heading) = await pumpApp(tester);
    location.emit(0, 0);
    heading.emit(0);
    await tester.pump();
    await frames(tester);

    expect(find.text('Schluckspecht'), findsOneWidget);
    expect(find.text('120'), findsOneWidget);
    expect(find.text('m'), findsOneWidget);
    expect(find.text('Antippen, um den Laden zu sehen'), findsOneWidget);
    expect(find.text('Route'), findsNothing, reason: 'Name noch verborgen');
    expect(find.text('90° O'), findsOneWidget); // Peilung
    expect(find.text('Nach rechts drehen'), findsOneWidget);

    await tester.tap(find.text('Antippen, um den Laden zu sehen'));
    await frames(tester);
    expect(find.text('Laden a'), findsOneWidget);
    expect(find.text('Route'), findsOneWidget);
    expect(find.text('Nächster (1/2)'), findsOneWidget);

    await tester.tap(find.text('Nächster (1/2)'));
    await frames(tester);
    expect(find.text('Laden b'), findsOneWidget);
    expect(find.text('300'), findsOneWidget);

    // Ein Ende: Dial-Ticker auslaufen lassen.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('auf Kurs → „Geradeaus“', (tester) async {
    final (location, heading) = await pumpApp(tester);
    location.emit(0, 0);
    heading.emit(88);
    await tester.pump();
    await frames(tester);
    expect(find.text('Geradeaus. Prost!'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Einheit umschalten auf Feet', (tester) async {
    final (location, heading) = await pumpApp(tester);
    location.emit(0, 0);
    heading.emit(0);
    await tester.pump();
    await frames(tester);
    await tester.tap(find.text('120')); // Zahl antippen wechselt die Einheit
    await frames(tester);
    expect(find.text('394'), findsOneWidget);
    expect(find.text('ft'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Kategorie-Auswahl öffnet sich und wechselt', (tester) async {
    final (location, heading) = await pumpApp(tester);
    location.emit(0, 0);
    await tester.pump();
    await tester.tap(find.text('Promille').first); // Kopf, nicht der Reiter
    await frames(tester);
    expect(find.text('Wohin soll die Nadel zeigen?'), findsOneWidget);
    await tester.tap(find.text('Tankstelle'));
    await frames(tester);
    expect(find.text('Wohin soll die Nadel zeigen?'), findsNothing);
    expect(find.text('Tankstelle'), findsOneWidget); // im Kopf
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Einheit im Sheet auf Fuß stellen, mit „Fertig“ schließen', (tester) async {
    final (location, heading) = await pumpApp(tester);
    location.emit(0, 0);
    heading.emit(0);
    await tester.pump();
    await frames(tester);
    await tester.tap(find.text('Promille').first); // Kopf, nicht der Reiter
    await frames(tester);
    await tester.tap(find.text('Fuß'));
    await frames(tester);
    await tester.tap(find.bySemanticsLabel('Schließen'));
    await frames(tester);
    expect(find.text('Entfernung in'), findsNothing);
    expect(find.text('394'), findsOneWidget);
    expect(find.text('ft'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Standort dauerhaft abgelehnt → Hinweis mit Einstellungen', (tester) async {
    final location = FakeLocationSource(status: LocationStatus.deniedForever);
    await pumpApp(tester, location: location);
    await tester.pump();
    expect(find.text('Kein Zugriff auf den Standort'), findsOneWidget);
    await tester.tap(find.text('Einstellungen öffnen'));
    expect(location.appSettingsOpened, 1);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (name, size) in [
    ('iPhone SE (1.)', Size(320, 568)),
    ('iPhone SE (3.)', Size(375, 667)),
    ('iPhone 13 mini', Size(375, 812)),
  ]) {
    testWidgets('$name mit großer Schrift: kein Überlauf, Kompass bleibt groß', (tester) async {
      final (location, heading) = await pumpApp(
        tester,
        size: size,
        textScale: 2,
        brightness: Brightness.dark,
      );
      location.emit(0, 0, accuracy: 2000);
      heading.emit(0, accuracy: 60);
      await tester.pump();
      await frames(tester);

      expect(tester.takeException(), isNull);
      final dial = tester.getSize(find.byType(CompassDial));
      expect(dial.shortestSide, greaterThan(size.width * 0.4), reason: 'Kompass: $dial');
      expect(find.text('120'), findsOneWidget);
      expect(find.textContaining('ungefährer Standort'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await frames(tester);
    });
  }
}
