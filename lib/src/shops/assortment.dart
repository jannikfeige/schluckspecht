import '../models/place.dart';

/// Getränkegruppen für Sortiment und Meldungen.
enum DrinkKind {
  beer('Bier', '🍺'),
  wine('Wein', '🍷'),
  sparkling('Sekt', '🥂'),
  spirits('Spirituosen', '🥃'),
  mixed('Mixgetränke', '🍹'),
  other('Sonstiges', '🧃');

  const DrinkKind(this.label, this.emoji);

  final String label;
  final String emoji;

  static DrinkKind? byName(String? name) =>
      DrinkKind.values.where((k) => k.name == name).firstOrNull;
}

/// Was OpenStreetMap über das Sortiment weiß (`drink:*`, `brewery`).
class OsmAssortment {
  const OsmAssortment({required this.kinds, required this.brands, required this.notes});

  /// Getränkegruppen, die laut OSM verkauft oder ausgeschenkt werden.
  final Set<DrinkKind> kinds;

  /// Biermarken aus `brewery=*` (bei Kneipen häufig eingetragen).
  final List<String> brands;

  /// Weitere Hinweise, z. B. „Fassbier“, „Craft Beer“.
  final List<String> notes;

  bool get isEmpty => kinds.isEmpty && brands.isEmpty && notes.isEmpty;

  static const Map<String, DrinkKind> _drinkKeys = {
    'drink:beer': DrinkKind.beer,
    'drink:craft_beer': DrinkKind.beer,
    'drink:wine': DrinkKind.wine,
    'drink:sparkling_wine': DrinkKind.sparkling,
    'drink:champagne': DrinkKind.sparkling,
    'drink:prosecco': DrinkKind.sparkling,
    'drink:spirits': DrinkKind.spirits,
    'drink:liquor': DrinkKind.spirits,
    'drink:whisky': DrinkKind.spirits,
    'drink:vodka': DrinkKind.spirits,
    'drink:gin': DrinkKind.spirits,
    'drink:rum': DrinkKind.spirits,
    'drink:schnapps': DrinkKind.spirits,
    'drink:cocktail': DrinkKind.mixed,
    'drink:cider': DrinkKind.other,
    'drink:mead': DrinkKind.other,
  };

  static OsmAssortment fromPlace(Place place) {
    final tags = place.tags;
    final kinds = <DrinkKind>{};
    final notes = <String>[];
    _drinkKeys.forEach((key, kind) {
      final v = tags[key];
      if (v != null && v != 'no') kinds.add(kind);
    });
    if ((tags['drink:beer'] ?? '').contains('draught') || tags['draught'] == 'yes') {
      notes.add('Fassbier');
    }
    if (tags['drink:craft_beer'] != null && tags['drink:craft_beer'] != 'no') {
      notes.add('Craft Beer');
    }
    if (tags['microbrewery'] == 'yes') notes.add('Eigene Brauerei');
    final brands = [
      for (final b in (tags['brewery'] ?? '').split(';'))
        if (b.trim().isNotEmpty && b.trim() != 'various') b.trim(),
    ];
    if (brands.isNotEmpty) kinds.add(DrinkKind.beer);
    return OsmAssortment(kinds: kinds, brands: brands, notes: notes);
  }
}

/// Typisches Sortiment je Ladentyp – eine Faustregel, kein Bestand.
class TypicalAssortment {
  const TypicalAssortment(this.summary, this.items);

  final String summary;
  final List<(DrinkKind, String)> items;

  static TypicalAssortment forPlace(Place place) {
    final shop = place.tags['shop'];
    final amenity = place.tags['amenity'];
    return switch (shop ?? amenity) {
      'alcohol' => const TypicalAssortment('Fachgeschäft für Spirituosen', [
        (DrinkKind.spirits, 'Wodka, Gin, Rum, Whisky, Likör'),
        (DrinkKind.wine, 'Wein'),
        (DrinkKind.sparkling, 'Sekt und Champagner'),
        (DrinkKind.beer, 'Bier, oft nur wenige Sorten'),
      ]),
      'beverages' => const TypicalAssortment('Getränkemarkt, meist in Kästen', [
        (DrinkKind.beer, 'Pils, Helles, Weizen, Radler im Kasten'),
        (DrinkKind.wine, 'Wein'),
        (DrinkKind.sparkling, 'Sekt'),
        (DrinkKind.spirits, 'Spirituosen'),
        (DrinkKind.other, 'Wasser, Saft, Limo'),
      ]),
      'wine' => const TypicalAssortment('Weinhandlung', [
        (DrinkKind.wine, 'Rot-, Weiß- und Roséwein'),
        (DrinkKind.sparkling, 'Sekt, Crémant, Champagner'),
        (DrinkKind.spirits, 'Obstbrand, Grappa'),
      ]),
      'kiosk' || 'convenience' => const TypicalAssortment('Späti oder Kiosk, oft lange offen', [
        (DrinkKind.beer, 'Bier gekühlt, Flasche und Dose'),
        (DrinkKind.mixed, 'Biermix, Alkopops, Dosen-Longdrinks'),
        (DrinkKind.spirits, 'Kurze und kleine Flaschen'),
        (DrinkKind.wine, 'Wein, wenige Sorten'),
        (DrinkKind.sparkling, 'Piccolo-Sekt'),
      ]),
      'supermarket' => const TypicalAssortment('Supermarkt, große Auswahl', [
        (DrinkKind.beer, 'Bier in Flasche, Dose und Kasten'),
        (DrinkKind.wine, 'Wein'),
        (DrinkKind.sparkling, 'Sekt'),
        (DrinkKind.spirits, 'Spirituosen'),
        (DrinkKind.mixed, 'Mixgetränke'),
      ]),
      'fuel' => const TypicalAssortment('Tankstellen-Shop, nachts oft die letzte Rettung', [
        (DrinkKind.beer, 'Bier gekühlt'),
        (DrinkKind.spirits, 'Kurze und kleine Flaschen'),
        (DrinkKind.wine, 'Wein und Sekt, wenige Sorten'),
      ]),
      'bar' || 'pub' || 'biergarten' => const TypicalAssortment('Zum Trinken vor Ort', [
        (DrinkKind.beer, 'Fassbier und Flaschenbier'),
        (DrinkKind.mixed, 'Longdrinks, oft auch Cocktails'),
        (DrinkKind.wine, 'Wein und Schorle'),
        (DrinkKind.spirits, 'Kurze'),
      ]),
      _ => const TypicalAssortment('Laden', [(DrinkKind.beer, 'Bier'), (DrinkKind.wine, 'Wein')]),
    };
  }
}

/// Vorschläge beim Melden, damit die Liste einheitlich bleibt.
const Map<DrinkKind, List<String>> kProductSuggestions = {
  DrinkKind.beer: ['Pils', 'Helles', 'Weizen', 'Radler', 'Export', 'Craft Beer', 'Alkoholfrei'],
  DrinkKind.wine: ['Rotwein', 'Weißwein', 'Rosé', 'Glühwein'],
  DrinkKind.sparkling: ['Sekt', 'Prosecco', 'Champagner', 'Piccolo'],
  DrinkKind.spirits: ['Wodka', 'Gin', 'Rum', 'Whisky', 'Jägermeister', 'Korn', 'Likör'],
  DrinkKind.mixed: ['Biermix', 'Mische in der Dose', 'Alkopop', 'Hard Seltzer'],
  DrinkKind.other: ['Cider', 'Met', 'Club-Mate', 'Eiswürfel'],
};
