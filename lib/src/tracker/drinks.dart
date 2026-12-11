import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Ein Getränk aus dem Katalog.
class DrinkDef {
  const DrinkDef({
    required this.id,
    required this.name,
    required this.size,
    required this.ml,
    required this.abv,
    required this.glass,
    required this.color,
  });

  final String id;
  final String name;
  final String size;
  final double ml;
  final double abv;
  final String glass;
  final Color color;
}

/// Getränkekatalog. Farben sind iOS-Systemfarben (Dark-Variante), passend zum Inhalt.
const List<DrinkDef> kDrinks = [
  DrinkDef(
    id: 'beer',
    name: 'Bier',
    size: '0,5 l',
    ml: 500,
    abv: 5,
    glass: 'pint',
    color: Color(0xFFFFB340),
  ),
  DrinkDef(
    id: 'smallbeer',
    name: 'Bier',
    size: '0,33 l',
    ml: 330,
    abv: 5,
    glass: 'pint',
    color: Color(0xFFFFB340),
  ),
  DrinkDef(
    id: 'wine',
    name: 'Wein',
    size: '0,2 l',
    ml: 200,
    abv: 12,
    glass: 'wine',
    color: Color(0xFFFF375F),
  ),
  DrinkDef(
    id: 'sekt',
    name: 'Sekt',
    size: '0,1 l',
    ml: 100,
    abv: 11,
    glass: 'flute',
    color: Color(0xFFFFD60A),
  ),
  DrinkDef(
    id: 'longdrink',
    name: 'Longdrink',
    size: '4 cl',
    ml: 40,
    abv: 40,
    glass: 'long',
    color: Color(0xFF63E6E2),
  ),
  DrinkDef(
    id: 'cocktail',
    name: 'Cocktail',
    size: '6 cl',
    ml: 60,
    abv: 40,
    glass: 'coupe',
    color: Color(0xFFFF9F0A),
  ),
  DrinkDef(
    id: 'shot',
    name: 'Shot',
    size: '2 cl',
    ml: 20,
    abv: 40,
    glass: 'shot',
    color: Color(0xFFBF5AF2),
  ),
  DrinkDef(
    id: 'water',
    name: 'Wasser',
    size: '0,3 l',
    ml: 300,
    abv: 0,
    glass: 'tumbler',
    color: Color(0xFF64D2FF),
  ),
];

const List<int> kDurations = [5, 15, 30, 45, 60, 90];

DrinkDef findDrink(String id) => kDrinks.firstWhere((d) => d.id == id, orElse: () => kDrinks.first);

DrinkDef get waterDrink => findDrink('water');

/// Gläser als kleine SVG-Pfade: Umriss in Label-Farbe, Füllung in Getränkefarbe.
const Map<String, ({String outline, String fill})> _shapes = {
  'pint': (
    outline: 'M7 3h18l-2.2 25.2a2 2 0 0 1-2 1.8H11.2a2 2 0 0 1-2-1.8z',
    fill: 'M8.1 10h15.8l-1.6 17.9a1 1 0 0 1-1 .9H10.7a1 1 0 0 1-1-.9z',
  ),
  'wine': (
    outline: 'M9 3h14c0 7.5-2.6 12-7 12s-7-4.5-7-12zM16 15v11M11 29h10',
    fill: 'M9.6 8.5h12.8c-.6 3.9-2.8 5.8-6.4 5.8s-5.8-1.9-6.4-5.8z',
  ),
  'flute': (
    outline: 'M12 3h8l-.6 12a3.4 3.4 0 0 1-6.8 0zM16 18.4V27M12 29h8',
    fill: 'M12.4 8h7.2l-.5 7a3.1 3.1 0 0 1-6.2 0z',
  ),
  'long': (
    outline: 'M10 6h12v21.5a1.5 1.5 0 0 1-1.5 1.5h-9a1.5 1.5 0 0 1-1.5-1.5zM19 2l-2 11',
    fill: 'M11 12h10v15.2a.8.8 0 0 1-.8.8h-8.4a.8.8 0 0 1-.8-.8z',
  ),
  'coupe': (
    outline: 'M6 6h20c-1 5.5-4.6 8.6-10 8.6S7 11.5 6 6zM16 14.6V27M11 29h10',
    fill: 'M8 8.5h16c-1.3 3.3-4 4.9-8 4.9s-6.7-1.6-8-4.9z',
  ),
  'shot': (
    outline: 'M10 12h12l-1.4 15.4a1.8 1.8 0 0 1-1.8 1.6h-5.6a1.8 1.8 0 0 1-1.8-1.6z',
    fill: 'M11 17h10l-.9 10.2a1 1 0 0 1-1 .8h-6.2a1 1 0 0 1-1-.8z',
  ),
  'tumbler': (
    outline: 'M8 7h16l-1.8 20.3a2 2 0 0 1-2 1.7h-8.4a2 2 0 0 1-2-1.7z',
    fill: 'M9.2 13h13.6l-1.3 14.1a1 1 0 0 1-1 .9h-9a1 1 0 0 1-1-.9z',
  ),
};

String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// Glas-Symbol eines Getränks.
class GlassIcon extends StatelessWidget {
  const GlassIcon(this.drink, {super.key, this.size = 30});

  final DrinkDef drink;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = _shapes[drink.glass] ?? _shapes['tumbler']!;
    final label = CupertinoDynamicColor.resolve(CupertinoColors.label, context);
    final svg =
        '<svg width="32" height="32" viewBox="0 0 32 32" xmlns="http://www.w3.org/2000/svg">'
        '<path d="${s.fill}" fill="${_hex(drink.color)}"/>'
        '<path d="${s.outline}" fill="none" stroke="${_hex(label)}" stroke-opacity=".55" '
        'stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/></svg>';
    return ExcludeSemantics(
      child: SvgPicture.string(svg, width: size, height: size),
    );
  }
}
