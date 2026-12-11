import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:schluckspecht/src/map/map_page.dart';
import 'package:schluckspecht/src/models/category.dart';
import 'package:schluckspecht/src/models/place.dart';
import 'package:schluckspecht/src/party/party_api.dart';
import 'package:schluckspecht/src/party/party_controller.dart';
import 'package:schluckspecht/src/services/overpass.dart';
import 'package:schluckspecht/src/shops/assortment.dart';
import 'package:schluckspecht/src/shops/shop_reports_api.dart';

import 'fakes.dart';

PartyState stateWith(List<PartyMember> members, {DateTime? endsAt}) => PartyState(
  uid: 'me',
  party: Party(
    id: 'p1',
    code: 'ABC123',
    name: 'Testparty',
    endsAt: endsAt ?? DateTime.now().add(const Duration(days: 30)),
  ),
  members: members,
  posts: const [],
);

PartyMember member(String id, String name, {double bac = 0.2}) => PartyMember(
  userId: id,
  displayName: name,
  color: '#63E6E2',
  bac: bac,
  limit: 0.5,
  updatedAt: DateTime.now(),
  joinedAt: DateTime.now(),
);

void main() {
  group('Sortiment aus OpenStreetMap', () {
    test('drink:* und brewery werden erkannt, „no“ nicht', () {
      const place = Place(
        id: 'node/1',
        lat: 0,
        lon: 0,
        tags: {
          'amenity': 'pub',
          'drink:wine': 'served',
          'drink:spirits': 'no',
          'drink:beer': 'draught',
          'brewery': 'Augustiner; Kindl ;various',
        },
      );
      final a = OsmAssortment.fromPlace(place);
      expect(a.kinds, {DrinkKind.wine, DrinkKind.beer});
      expect(a.brands, ['Augustiner', 'Kindl']);
      expect(a.notes, contains('Fassbier'));
    });

    test('ohne Angaben leer; typisches Sortiment je Ladentyp', () {
      const kiosk = Place(id: 'node/2', lat: 0, lon: 0, tags: {'shop': 'kiosk'});
      expect(OsmAssortment.fromPlace(kiosk).isEmpty, isTrue);
      final typical = TypicalAssortment.forPlace(kiosk);
      expect(typical.items.map((i) => i.$1), contains(DrinkKind.beer));
      const fuel = Place(id: 'node/3', lat: 0, lon: 0, tags: {'amenity': 'fuel'});
      expect(TypicalAssortment.forPlace(fuel).summary, contains('Tankstelle'));
    });

    test('Preise einlesen', () {
      expect(parsePriceCents('1,49'), 149);
      expect(parsePriceCents('2 €'), 200);
      expect(parsePriceCents('0.99'), 99);
      expect(parsePriceCents(''), isNull);
      expect(parsePriceCents('abc'), isNull);
      expect(parsePriceCents('-1'), isNull);
      expect(parsePriceCents('5000'), isNull);
    });

    test('Preisanzeige mit Komma', () {
      final r = ShopReport(
        id: 'x',
        kind: DrinkKind.beer,
        product: 'Pils',
        priceCents: 105,
        createdAt: DateTime(2026),
        confirms: 0,
        disputes: 0,
        mine: false,
        myVote: 0,
      );
      expect(r.priceLabel, '1,05 €');
    });
  });

  group('Karte', () {
    test('Kartenausschnitt-Abfrage fasst Selektoren zusammen und begrenzt', () {
      final q = OverpassClient.buildBoxQuery(
        [categoryById('kiosk'), categoryById('liquor'), categoryById('bar')],
        52.5,
        13.3,
        52.6,
        13.5,
      );
      expect(
        q,
        contains(
          'nwr["shop"~"^(kiosk|convenience|alcohol)\$"](52.50000,13.30000,52.60000,13.50000);',
        ),
      );
      expect(q, contains('nwr["amenity"~"^(bar|pub|biergarten)\$"]'));
      expect(q, contains('out center tags qt 400;'));
    });

    test('Ort → Kategorie für das Symbol', () {
      const pub = Place(id: 'node/1', lat: 0, lon: 0, tags: {'amenity': 'pub'});
      expect(categoryOfPlace(pub, kCategories)?.id, 'bar');
      const odd = Place(id: 'node/2', lat: 0, lon: 0, tags: {'shop': 'bakery'});
      expect(categoryOfPlace(odd, kCategories)?.id, 'any');
    });

    test('lädt nur bei neuem Ausschnitt oder Filter; weit weg: gar nicht', () async {
      final search = FakeAreaSearch()
        ..places = [
          const Place(id: 'node/1', lat: 52.52, lon: 13.4, tags: {'shop': 'kiosk'}),
        ];
      final shops = MapShopsController(search: search, initial: {'kiosk'});
      final bounds = LatLngBounds(const LatLng(52.51, 13.39), const LatLng(52.53, 13.41));

      await shops.load(bounds, 10);
      expect(shops.tooFar, isTrue);
      expect(search.calls, isEmpty);

      await shops.load(bounds, 15);
      expect(search.calls, ['kiosk']);
      expect(shops.places, hasLength(1));

      // kleiner Schwenk innerhalb des Puffers: kein neuer Abruf
      await shops.load(
        LatLngBounds(const LatLng(52.512, 13.392), const LatLng(52.532, 13.412)),
        15,
      );
      expect(search.calls, hasLength(1));

      shops.toggle('bar');
      expect(shops.selected, {'kiosk', 'bar'});
      await shops.load(bounds, 15);
      expect(search.calls.last, 'kiosk,bar');

      shops.toggle('any');
      expect(shops.selected, {'any'});
      shops.toggle('any');
      expect(shops.selected, {'any'}, reason: 'nie leer');
      shops.dispose();
    });
  });

  group('Party', () {
    test('starten, Stand gedrosselt teilen, verlassen', () async {
      final api = FakePartyApi()..state = stateWith([member('me', 'Jannik')]);
      final store = MemoryPartyLocalStore();
      var now = DateTime(2026, 12, 11, 21);
      final p = PartyController(api: api, store: store, clock: () => now);
      await p.start();
      expect(p.inParty, isFalse);

      await p.startOrJoin(name: 'Freitag', displayName: 'Jannik', color: '#FF9F0A');
      expect(p.inParty, isTrue);
      expect(p.status, PartyStatus.ready);
      expect(store.value.code, 'ABC123');
      expect(store.value.color, '#FF9F0A');
      expect(api.calls, contains('subscribe'));

      await p.syncStatus(0.3, 0.5);
      await p.syncStatus(0.31, 0.5); // kaum Änderung, kurz danach: nicht senden
      expect(api.statuses, [(0.3, 0.5)]);
      now = now.add(const Duration(seconds: 20));
      await p.syncStatus(0.32, 0.5);
      expect(api.statuses, hasLength(2));
      now = now.add(const Duration(seconds: 5));
      await p.syncStatus(0.42, 0.5); // großer Sprung: sofort
      expect(api.statuses, hasLength(3));

      await p.leave();
      expect(p.inParty, isFalse);
      expect(store.value.displayName, 'Jannik', reason: 'Name bleibt gemerkt');
      expect(api.calls, contains('unsubscribe'));
      p.dispose();
    });

    test('beendete Party wird beim Verbinden verlassen', () async {
      final api = FakePartyApi()..state = stateWith([member('me', 'X')], endsAt: DateTime(2020));
      final store = MemoryPartyLocalStore()
        ..value = const PartyLocal(partyId: 'p1', code: 'ABC123', displayName: 'X');
      final p = PartyController(api: api, store: store);
      await p.start();
      expect(p.inParty, isFalse);
      expect(p.error, contains('vorbei'));
      p.dispose();
    });

    test('Fehler beim Beitreten wird weitergereicht, Zustand bleibt', () async {
      final api = FakePartyApi()..failWith = Exception('Keine laufende Party');
      final p = PartyController(api: api, store: MemoryPartyLocalStore());
      await p.start();
      await expectLater(
        p.startOrJoin(code: 'ZZZZZZ', name: 'x', displayName: 'Y', color: '#63E6E2'),
        throwsException,
      );
      expect(p.inParty, isFalse);
      expect(p.busy, isFalse);
      p.dispose();
    });

    test('Zustimmung bleibt beim Verlassen, Löschen setzt alles zurück', () async {
      final api = FakePartyApi()..state = stateWith([member('me', 'Jannik')]);
      final store = MemoryPartyLocalStore();
      final p = PartyController(api: api, store: store);
      await p.start();
      await p.acceptConsent();
      await p.startOrJoin(name: 'Test', displayName: 'Jannik', color: '#63E6E2');
      expect(store.value.consent, isTrue);
      await p.leave();
      expect(store.value.consent, isTrue);

      await p.startOrJoin(name: 'Test', displayName: 'Jannik', color: '#63E6E2');
      await p.deleteMyData();
      expect(api.calls, contains('deleteMyData'));
      expect(p.inParty, isFalse);
      expect(store.value.consent, isFalse);
      expect(store.value.displayName, 'Jannik');
      expect(PartyLocal.fromJson(store.value.toJson()).consent, isFalse);
      p.dispose();
    });

    test('Löschen schlägt fehl: Party und Zustimmung bleiben', () async {
      final api = FakePartyApi()..state = stateWith([member('me', 'Jannik')]);
      final store = MemoryPartyLocalStore();
      final p = PartyController(api: api, store: store);
      await p.start();
      await p.acceptConsent();
      await p.startOrJoin(name: 'Test', displayName: 'Jannik', color: '#63E6E2');
      api.failWith = Exception('Keine Verbindung');
      await expectLater(p.deleteMyData(), throwsException);
      expect(p.inParty, isTrue);
      expect(store.value.consent, isTrue);
      expect(p.busy, isFalse);
      p.dispose();
    });

    test('ohne Server: nichts passiert', () async {
      final api = FakePartyApi(configured: false);
      final store = MemoryPartyLocalStore()..value = const PartyLocal(partyId: 'p1');
      final p = PartyController(api: api, store: store);
      await p.start();
      expect(api.calls, isEmpty);
      p.dispose();
    });
  });

  testWidgets('Farbwerte der Party sind gültige Hexfarben', (tester) async {
    for (final c in kPartyColors) {
      expect(RegExp(r'^#[0-9A-F]{6}$').hasMatch(c), isTrue, reason: c);
    }
    expect(const Color(0xFF63E6E2).toARGB32(), 0xFF63E6E2);
  });
}
