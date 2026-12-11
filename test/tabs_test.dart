import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schluckspecht/src/app.dart';
import 'package:schluckspecht/src/ui/root_tabs.dart';
import 'package:schluckspecht/src/party/party_api.dart';
import 'package:schluckspecht/src/party/party_controller.dart';
import 'package:schluckspecht/src/shops/assortment.dart';
import 'package:schluckspecht/src/tracker/tracker_controller.dart';
import 'package:schluckspecht/src/tracker/tracker_model.dart';

import 'fakes.dart';

Future<void> frames(WidgetTester tester, [int count = 14]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

class Harness {
  Harness(this.location, this.heading, this.tracker, this.party, this.partyApi, this.reports);

  final FakeLocationSource location;
  final FakeHeadingSource heading;
  final TrackerController tracker;
  final PartyController party;
  final FakePartyApi partyApi;
  final FakeShopReportsApi reports;
}

Future<Harness> pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(393 * 3, 852 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final location = FakeLocationSource();
  final heading = FakeHeadingSource();
  final controller = buildController(location: location, heading: heading);
  final tracker = TrackerController(storage: MemoryTrackerStorage());
  final partyApi = FakePartyApi();
  final party = PartyController(api: partyApi, store: MemoryPartyLocalStore());
  final reports = FakeShopReportsApi();
  addTearDown(controller.dispose);
  addTearDown(tracker.dispose);
  addTearDown(party.dispose);
  await tester.pumpWidget(
    SchluckspechtApp(
      controller: controller,
      tracker: tracker,
      party: party,
      reports: reports,
      areaSearch: FakeAreaSearch(),
    ),
  );
  await tester.pump();
  return Harness(location, heading, tracker, party, partyApi, reports);
}

Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: find.byType(GlassTabBar), matching: find.text(label)));
  await frames(tester);
}

Future<void> finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await frames(tester, 4);
}

void main() {
  testWidgets('Promille: Profil einrichten, Getränk eintragen, Liste und Ring', (tester) async {
    final h = await pumpApp(tester);
    await openTab(tester, 'Promille');
    expect(find.text('Promille im Blick'), findsOneWidget);

    await tester.tap(find.text('Profil einrichten'));
    await frames(tester);
    expect(find.text('Willkommen'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Los geht’s'));
    await frames(tester);
    expect(find.textContaining('Gewicht eintragen'), findsOneWidget, reason: 'Gewicht ist Pflicht');

    await tester.enterText(find.widgetWithText(CupertinoTextField, 'kg'), '80');
    await tester.tap(find.bySemanticsLabel('Los geht’s'));
    await frames(tester);
    expect(h.tracker.profile!.weight, 80);
    expect(find.text('Dein Stand'), findsWidgets);
    expect(find.text('Getränk eintragen'), findsOneWidget);

    await tester.tap(find.text('Getränk eintragen'));
    await frames(tester);
    expect(find.text('Was trinkst du?'), findsOneWidget);
    expect(find.textContaining('g Alkohol'), findsOneWidget, reason: 'Vorschau');
    await tester.tap(find.bySemanticsLabel('Hinzufügen'));
    await frames(tester, 20);
    expect(h.tracker.evening!.drinks.single.name, 'Bier');
    expect(find.text('Heute getrunken'), findsOneWidget);
    expect(find.textContaining('0,5 l, 5 %, 30 min'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('Party: starten über das Sheet, Mitglieder live', (tester) async {
    final h = await pumpApp(tester);
    h.partyApi.state = PartyState(
      uid: 'me',
      party: Party(
        id: 'p1',
        code: 'ABC123',
        name: 'Freitagabend',
        endsAt: DateTime.now().add(const Duration(days: 1)),
      ),
      members: [
        PartyMember(
          userId: 'me',
          displayName: 'Jannik',
          color: '#63E6E2',
          bac: 0.3,
          limit: 0.5,
          updatedAt: DateTime.now(),
          joinedAt: DateTime.now(),
        ),
        PartyMember(
          userId: 'l',
          displayName: 'Lena',
          color: '#FF9F0A',
          bac: 0.6,
          limit: 0.5,
          updatedAt: DateTime.now(),
          joinedAt: DateTime.now(),
        ),
      ],
      posts: const [],
    );
    await openTab(tester, 'Party');
    expect(find.text('Gemeinsam unterwegs'), findsOneWidget);
    await tester.tap(find.text('Party starten'));
    await frames(tester);
    // Erst die Zustimmung, dann das Sheet.
    expect(find.text('Bevor du mitmachst'), findsOneWidget);
    await tester.tap(find.text('Zustimmen'));
    await frames(tester);
    await tester.tap(find.bySemanticsLabel('Starten'));
    await frames(tester);
    expect(find.textContaining('Name fehlt'), findsOneWidget);
    await tester.enterText(find.widgetWithText(CupertinoTextField, 'z. B. Jannik'), 'Jannik');
    await tester.tap(find.bySemanticsLabel('Starten'));
    await frames(tester, 20);
    expect(h.partyApi.calls.first, startsWith('create'));
    expect(find.text('Code ABC123'), findsOneWidget);
    expect(find.text('Lena'), findsOneWidget);
    expect(find.text('0,6 ‰'), findsOneWidget);
    expect(find.bySemanticsLabel('Freunde einladen'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('Party: ohne Zustimmung kein Start, Daten löschen', (tester) async {
    final h = await pumpApp(tester);
    await openTab(tester, 'Party');
    await tester.tap(find.text('Party starten'));
    await frames(tester);
    await tester.tap(find.text('Abbrechen'));
    await frames(tester);
    // Kein Sheet, kein Serveraufruf, Zustimmung nicht gemerkt.
    expect(find.bySemanticsLabel('Starten'), findsNothing);
    expect(h.partyApi.calls.where((c) => c.startsWith('create')), isEmpty);
    expect(h.party.local.consent, isFalse);

    await tester.scrollUntilVisible(find.text('Meine Daten löschen'), 200);
    await tester.tap(find.text('Meine Daten löschen'));
    await frames(tester);
    expect(find.text('Alles auf dem Server löschen?'), findsOneWidget);
    await tester.tap(find.text('Löschen'));
    await frames(tester, 20);
    expect(h.partyApi.calls, contains('deleteMyData'));
    expect(find.text('Deine Daten sind gelöscht'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('Kompass: Details zeigen Sortiment und Meldung geht raus', (tester) async {
    final h = await pumpApp(tester);
    h.location.emit(0, 0);
    h.heading.emit(0);
    await tester.pump();
    await frames(tester);
    await tester.tap(find.text('Antippen, um den Laden zu sehen'));
    await frames(tester);
    await tester.tap(find.bySemanticsLabel('Details und Sortiment'));
    await frames(tester, 20);
    expect(find.text('Von der Community'), findsOneWidget);
    expect(find.text('Typisch für Kiosk'), findsOneWidget);
    expect(find.text('Als Erstes melden, was es hier gibt'), findsOneWidget);
    expect(h.reports.calls.single, 'load node/a'.replaceFirst('node/', ''));

    await tester.tap(find.text('Als Erstes melden, was es hier gibt'));
    await frames(tester);
    await tester.tap(find.text('Helles'));
    await tester.enterText(find.widgetWithText(CupertinoTextField, '1,49'), '1,79');
    await tester.tap(find.bySemanticsLabel('Senden'));
    await frames(tester, 20);
    expect(h.reports.calls, contains('add a beer Helles 179'));
    expect(find.text('Helles'), findsOneWidget);
    expect(find.text('1,79 €'), findsOneWidget);
    expect(DrinkKind.beer.label, 'Bier');
    await finish(tester);
  });

  testWidgets('Heimweg zeigt Hinweis ohne Profil', (tester) async {
    await pumpApp(tester);
    await openTab(tester, 'Heimweg');
    expect(find.text('Unter 0,5 ‰'), findsOneWidget);
    expect(find.textContaining('Profil ein'), findsWidgets);
    expect(find.text('Im Notfall: 112'), findsOneWidget);
    await finish(tester);
  });
}
