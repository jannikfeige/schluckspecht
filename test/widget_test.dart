import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schluckspecht/src/app.dart';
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
  }) async {
    tester.view.physicalSize = const Size(393 * 3, 852 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final loc = location ?? FakeLocationSource();
    final heading = FakeHeadingSource();
    final controller = buildController(location: loc, heading: heading);
    addTearDown(controller.dispose);
    await tester.pumpWidget(SchluckspechtApp(controller: controller));
    await tester.pump();
    return (loc, heading);
  }

  testWidgets('zeigt Entfernung, Peilung und versteckt den Namen', (tester) async {
    final (location, heading) = await pumpApp(tester);
    location.emit(0, 0);
    heading.emit(0);
    await tester.pump();
    await frames(tester);

    expect(find.text('SCHLUCKSPECHT'), findsOneWidget);
    expect(find.text('120'), findsOneWidget);
    expect(find.text('m'), findsOneWidget);
    expect(find.text('TIPPEN ZUM AUFDECKEN'), findsOneWidget);
    expect(find.text('Laden a'), findsNothing);
    expect(find.text('90° O'), findsOneWidget); // Peilung
    expect(find.text('Nach rechts drehen  →'), findsOneWidget);

    await tester.tap(find.text('TIPPEN ZUM AUFDECKEN'));
    await frames(tester);
    expect(find.text('Laden a'), findsOneWidget);
    expect(find.text('Route'), findsOneWidget);
    expect(find.text('Nächster  1/2'), findsOneWidget);

    await tester.tap(find.text('Nächster  1/2'));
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
    expect(find.text('Geradeaus! Prost 🍻'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Einheit umschalten auf Feet', (tester) async {
    final (location, heading) = await pumpApp(tester);
    location.emit(0, 0);
    heading.emit(0);
    await tester.pump();
    await frames(tester);
    await tester.tap(find.text('METER'));
    await tester.pump();
    expect(find.text('FEET'), findsOneWidget);
    expect(find.text('394'), findsOneWidget);
    expect(find.text('ft'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Kategorie-Auswahl öffnet sich und wechselt', (tester) async {
    final (location, heading) = await pumpApp(tester);
    location.emit(0, 0);
    await tester.pump();
    await tester.tap(find.text('KATEGORIE WECHSELN'));
    await frames(tester);
    expect(find.text('Wohin soll die Nadel zeigen?'), findsOneWidget);
    await tester.tap(find.text('Tankstelle'));
    await frames(tester);
    expect(find.text('Wohin soll die Nadel zeigen?'), findsNothing);
    expect(find.text('Tankstelle'), findsOneWidget); // im Kopf
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Standort dauerhaft abgelehnt → Hinweis mit Einstellungen', (tester) async {
    final location = FakeLocationSource(status: LocationStatus.deniedForever);
    await pumpApp(tester, location: location);
    await tester.pump();
    expect(find.text('Standort gesperrt'), findsOneWidget);
    await tester.tap(find.text('Einstellungen öffnen'));
    expect(location.appSettingsOpened, 1);
    await tester.pumpWidget(const SizedBox());
  });
}
