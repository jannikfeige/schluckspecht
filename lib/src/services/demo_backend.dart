import 'dart:typed_data';

import '../party/party_api.dart';
import '../shops/assortment.dart';
import '../shops/shop_reports_api.dart';
import '../tracker/calc.dart';
import '../tracker/drinks.dart';
import '../tracker/tracker_model.dart';

/// Party ohne Server, für den Demo-Modus und Screenshots.
class DemoPartyApi implements PartyApi {
  DemoPartyApi({this.joined = false}) {
    final now = DateTime.now();
    _members = [
      PartyMember(
        userId: 'me',
        displayName: 'Jannik',
        color: '#63E6E2',
        bac: 0.3,
        limit: 0.8,
        updatedAt: now,
        joinedAt: now,
      ),
      PartyMember(
        userId: 'l',
        displayName: 'Lena',
        color: '#FF9F0A',
        bac: 0.3,
        limit: 0.6,
        updatedAt: now,
        joinedAt: now,
      ),
      PartyMember(
        userId: 't',
        displayName: 'Tom',
        color: '#64D2FF',
        bac: 0.5,
        limit: 0.5,
        updatedAt: now,
        joinedAt: now,
      ),
      PartyMember(
        userId: 'm',
        displayName: 'Mia',
        color: '#FF375F',
        bac: 0.2,
        limit: 0.5,
        updatedAt: now.subtract(const Duration(minutes: 24)),
        joinedAt: now,
      ),
    ];
    _posts = [
      PartyPost(
        id: 'p1',
        userId: 't',
        body: 'Wer kommt noch mit zur Bar um die Ecke?',
        imageUrl: null,
        createdAt: now.subtract(const Duration(minutes: 12)),
        reactions: const [
          PartyReaction('l', '🍻'),
          PartyReaction('m', '🍻'),
          PartyReaction('me', '😂'),
        ],
      ),
      PartyPost(
        id: 'p2',
        userId: 'l',
        body: 'Erste Runde geht auf mich 🍻',
        imageUrl: null,
        createdAt: now.subtract(const Duration(minutes: 48)),
        reactions: const [PartyReaction('t', '❤️')],
      ),
    ];
  }

  late List<PartyMember> _members;
  late List<PartyPost> _posts;
  bool joined;
  final _party = Party(
    id: 'demo',
    code: 'K7Q2MX',
    name: 'Freitagabend',
    endsAt: DateTime.now().add(const Duration(hours: 20)),
  );

  @override
  bool get configured => true;

  @override
  Future<Party> create(String name, String displayName, String color) async {
    joined = true;
    return _party;
  }

  @override
  Future<Party> join(String code, String displayName, String color) async {
    joined = true;
    return _party;
  }

  @override
  Future<void> leave(String partyId) async => joined = false;

  @override
  Future<PartyState?> load(String partyId) async =>
      joined ? PartyState(uid: 'me', party: _party, members: _members, posts: _posts) : null;

  @override
  Future<void> updateStatus(String partyId, double bac, double limit) async {}

  @override
  Future<void> post(String partyId, String? body, Uint8List? jpeg) async {
    _posts = [
      PartyPost(
        id: 'p${_posts.length + 1}',
        userId: 'me',
        body: body,
        imageUrl: null,
        createdAt: DateTime.now(),
        reactions: const [],
      ),
      ..._posts,
    ];
  }

  @override
  Future<void> react(String partyId, String postId, String emoji, bool on) async {}

  @override
  Future<void> deletePost(String postId) async => _posts = [..._posts.where((p) => p.id != postId)];

  @override
  Future<void> deleteMyData() async => joined = false;

  @override
  Future<void Function()> subscribe(String partyId, void Function() onChange) async => () {};
}

/// Sortiments-Meldungen ohne Server.
class DemoShopReportsApi implements ShopReportsApi {
  final Map<String, List<ShopReport>> _byShop = {
    'node/1': [
      ShopReport(
        id: 'r1',
        kind: DrinkKind.beer,
        product: 'Augustiner Helles 0,5 l',
        priceCents: 179,
        createdAt: DateTime.now(),
        confirms: 6,
        disputes: 0,
        mine: false,
        myVote: 0,
      ),
      ShopReport(
        id: 'r2',
        kind: DrinkKind.spirits,
        product: 'Jägermeister 2 cl',
        priceCents: 120,
        createdAt: DateTime.now(),
        confirms: 3,
        disputes: 1,
        mine: false,
        myVote: 0,
      ),
      ShopReport(
        id: 'r3',
        kind: DrinkKind.mixed,
        product: 'Club-Mate Wodka in der Dose',
        priceCents: 299,
        createdAt: DateTime.now(),
        confirms: 1,
        disputes: 0,
        mine: false,
        myVote: 0,
      ),
    ],
  };

  @override
  bool get configured => true;

  @override
  Future<List<ShopReport>> load(String osmId) async => [...?_byShop[osmId]];

  @override
  Future<void> add(String osmId, DrinkKind kind, String product, int? priceCents) async {
    (_byShop[osmId] ??= []).add(
      ShopReport(
        id: 'r${DateTime.now().microsecondsSinceEpoch}',
        kind: kind,
        product: product,
        priceCents: priceCents,
        createdAt: DateTime.now(),
        confirms: 0,
        disputes: 0,
        mine: true,
        myVote: 0,
      ),
    );
  }

  @override
  Future<void> vote(String reportId, int vote) async {}

  @override
  Future<void> delete(String reportId) async {
    for (final list in _byShop.values) {
      list.removeWhere((r) => r.id == reportId);
    }
  }
}

/// Ein angefangener Abend mit Profil, damit der Promille-Reiter im Demo-Modus etwas zeigt.
MemoryTrackerStorage demoTrackerStorage() {
  final now = DateTime.now().millisecondsSinceEpoch;
  const min = 60 * 1000;
  final data = TrackerData(
    profile: const TrackerProfile(
      sex: Sex.male,
      weight: 80,
      height: 182,
      age: 27,
      limit: 0.8,
      homeAddress: 'Kastanienallee 12, Berlin',
      contactName: 'Leonie',
      contactPhone: '+49 151 2345678',
    ),
    evening: Evening.start(now - 150 * min),
  );
  DrinkEntry entry(String id, int startAgo, int minutes) {
    final d = findDrink(id);
    return DrinkEntry(
      id: newId(),
      drinkId: d.id,
      name: d.name,
      size: d.size,
      ml: d.ml,
      abv: d.abv,
      start: now - startAgo * min,
      end: now - startAgo * min + minutes * min,
    );
  }

  data.evening.drinks.addAll([
    entry('beer', 140, 35),
    entry('beer', 95, 30),
    entry('water', 60, 1),
    entry('longdrink', 40, 25),
  ]);
  return MemoryTrackerStorage(data.encode());
}
