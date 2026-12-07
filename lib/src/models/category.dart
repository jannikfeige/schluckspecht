/// Eine Art von Ziel, zu dem der Kompass zeigen kann.
class PlaceCategory {
  const PlaceCategory({
    required this.id,
    required this.emoji,
    required this.label,
    required this.description,
    required this.searchLabel,
    required this.selectors,
    String? shortLabel,
  }) : shortLabel = shortLabel ?? label;

  /// Stabile ID zum Speichern der Auswahl.
  final String id;
  final String emoji;
  final String label;

  /// Kurzform für den Chip oben (wenig Platz).
  final String shortLabel;
  final String description;

  /// Für „Suche nach …“, z. B. „Spirituosenläden“.
  final String searchLabel;

  /// OpenStreetMap-Tag-Filter im Overpass-Format, z. B. `["shop"="alcohol"]`.
  final List<String> selectors;

  @override
  String toString() => 'PlaceCategory($id)';
}

const _alcohol = '["shop"="alcohol"]';
const _beverages = '["shop"="beverages"]';
const _wine = '["shop"="wine"]';
const _kiosk = '["shop"="kiosk"]';
const _convenience = '["shop"="convenience"]';

/// Alle Kategorien. Die erste ist die Standardauswahl.
const List<PlaceCategory> kCategories = [
  PlaceCategory(
    id: 'any',
    emoji: '🧭',
    label: 'Hauptsache Promille',
    shortLabel: 'Promille',
    description: 'Spirituosen, Getränkemarkt, Wein, Späti & Kiosk',
    searchLabel: 'allem mit Promille',
    selectors: [_alcohol, _beverages, _wine, _kiosk, _convenience],
  ),
  PlaceCategory(
    id: 'liquor',
    emoji: '🥃',
    label: 'Spirituosen',
    description: 'Schnaps- und Spirituosenläden',
    searchLabel: 'Spirituosenläden',
    selectors: [_alcohol],
  ),
  PlaceCategory(
    id: 'beverages',
    emoji: '🍺',
    label: 'Getränkemarkt',
    description: 'Kästen schleppen wie ein Profi',
    searchLabel: 'Getränkemärkten',
    selectors: [_beverages],
  ),
  PlaceCategory(
    id: 'kiosk',
    emoji: '🏪',
    label: 'Späti & Kiosk',
    description: 'Späti, Kiosk, Trinkhalle, Minimarkt',
    searchLabel: 'Spätis & Kiosken',
    selectors: [_kiosk, _convenience],
  ),
  PlaceCategory(
    id: 'wine',
    emoji: '🍷',
    label: 'Weinhandlung',
    description: 'Für die feineren Pinkel',
    searchLabel: 'Weinhandlungen',
    selectors: [_wine],
  ),
  PlaceCategory(
    id: 'fuel',
    emoji: '⛽',
    label: 'Tankstelle',
    description: 'Nachts die letzte Rettung',
    searchLabel: 'Tankstellen',
    selectors: ['["amenity"="fuel"]'],
  ),
  PlaceCategory(
    id: 'supermarket',
    emoji: '🛒',
    label: 'Supermarkt',
    description: 'Supermärkte & Discounter',
    searchLabel: 'Supermärkten',
    selectors: ['["shop"="supermarket"]'],
  ),
  PlaceCategory(
    id: 'bar',
    emoji: '🍻',
    label: 'Kneipe & Bar',
    description: 'Bars, Kneipen, Biergärten',
    searchLabel: 'Kneipen & Bars',
    selectors: ['["amenity"="bar"]', '["amenity"="pub"]', '["amenity"="biergarten"]'],
  ),
];

/// Kategorie zur gespeicherten ID, sonst die Standardkategorie.
PlaceCategory categoryById(String? id) =>
    kCategories.firstWhere((c) => c.id == id, orElse: () => kCategories.first);
