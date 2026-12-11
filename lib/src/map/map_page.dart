import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../compass_controller.dart';
import '../geo.dart';
import '../models/category.dart';
import '../models/place.dart';
import '../services/overpass.dart';
import '../shops/shop_reports_api.dart';
import '../shops/shop_sheet.dart';
import '../theme.dart';
import '../ui/common.dart';

/// Unter dieser Zoomstufe wird nicht gesucht (zu großer Ausschnitt).
const double minSearchZoom = 12.5;

/// Kategorie, zu der ein Ort gehört (für das Symbol auf der Karte).
PlaceCategory? categoryOfPlace(Place place, Iterable<PlaceCategory> among) {
  final pattern = RegExp(r'^\["([^"]+)"="([^"]+)"\]$');
  for (final c in among) {
    if (c.id == 'any') continue;
    for (final s in c.selectors) {
      final m = pattern.firstMatch(s);
      if (m != null && place.tags[m.group(1)!] == m.group(2)) return c;
    }
  }
  return among.where((c) => c.id == 'any').firstOrNull;
}

/// Läden im sichtbaren Kartenausschnitt, mit Filter.
class MapShopsController extends ChangeNotifier {
  MapShopsController({required this.search, required Set<String> initial})
    : _selected = initial.isEmpty ? {'any'} : initial;

  final PlaceAreaSearch search;
  Set<String> _selected;
  List<Place> _places = const [];
  bool _loading = false;
  String? _error;
  bool _tooFar = false;
  ({double s, double w, double n, double e, String key})? _loaded;
  int _generation = 0;
  bool _disposed = false;

  Set<String> get selected => _selected;
  List<Place> get places => _places;
  bool get loading => _loading;
  String? get error => _error;
  bool get tooFar => _tooFar;

  List<PlaceCategory> get categories => [
    for (final c in kCategories)
      if (_selected.contains(c.id)) c,
  ];

  String get _key => (_selected.toList()..sort()).join(',');

  void toggle(String id) {
    final next = {..._selected};
    if (id == 'any') {
      next
        ..clear()
        ..add('any');
    } else {
      next.remove('any');
      if (!next.remove(id)) next.add(id);
      if (next.isEmpty) next.add('any');
    }
    _selected = next;
    _loaded = null;
    _places = const [];
    // Laufende Abfrage für den alten Filter verwerfen.
    _generation++;
    _loading = false;
    _notify();
  }

  /// Lädt nach, wenn der Ausschnitt nicht schon geladen ist.
  Future<void> load(LatLngBounds bounds, double zoom, {bool force = false}) async {
    if (zoom < minSearchZoom) {
      _tooFar = true;
      _notify();
      return;
    }
    _tooFar = false;
    final l = _loaded;
    if (!force &&
        l != null &&
        l.key == _key &&
        bounds.south >= l.s &&
        bounds.west >= l.w &&
        bounds.north <= l.n &&
        bounds.east <= l.e) {
      _notify();
      return;
    }
    // Etwas größer laden, damit kleines Verschieben nicht gleich neu lädt.
    final dLat = (bounds.north - bounds.south) * 0.3;
    final dLon = (bounds.east - bounds.west) * 0.3;
    final box = (
      s: bounds.south - dLat,
      w: bounds.west - dLon,
      n: bounds.north + dLat,
      e: bounds.east + dLon,
      key: _key,
    );
    final generation = ++_generation;
    _loading = true;
    _error = null;
    _notify();
    try {
      final places = await search.searchBox(categories, box.s, box.w, box.n, box.e);
      if (_disposed || generation != _generation) return;
      _places = places;
      _loaded = box;
    } catch (_) {
      if (_disposed || generation != _generation) return;
      _error = 'Kartendienst nicht erreichbar';
    }
    _loading = false;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Reiter „Karte“: Läden in der Umgebung mit Filter.
class MapPage extends StatefulWidget {
  const MapPage({
    super.key,
    required this.compass,
    required this.search,
    required this.reports,
    required this.onShowInCompass,
  });

  final CompassController compass;
  final PlaceAreaSearch search;
  final ShopReportsApi reports;

  /// Laden als Kompassziel setzen und zum Kompass wechseln.
  final void Function(Place place) onShowInCompass;

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  final _map = MapController();
  late final MapShopsController _shops = MapShopsController(
    search: widget.search,
    initial: {widget.compass.category.id},
  );
  Timer? _debounce;
  bool _ready = false;
  bool _userMoved = false;
  (double, double)? _lastPosition;

  static const _fallback = LatLng(52.5200, 13.4050);

  LatLng? get _me {
    final p = widget.compass.position;
    return p == null ? null : LatLng(p.lat, p.lon);
  }

  @override
  void initState() {
    super.initState();
    widget.compass.addListener(_onCompass);
  }

  @override
  void dispose() {
    widget.compass.removeListener(_onCompass);
    _debounce?.cancel();
    _shops.dispose();
    super.dispose();
  }

  void _onCompass() {
    // Der Kompass meldet sich bei jeder Drehung; neu zeichnen nur bei neuer Position.
    final p = widget.compass.position;
    final key = p == null ? null : (p.lat, p.lon);
    if (key == _lastPosition) return;
    _lastPosition = key;
    // Sobald der Standort da ist, einmal dorthin springen (solange nicht selbst verschoben).
    final me = _me;
    if (_ready && !_userMoved && me != null) {
      _userMoved = true;
      _map.move(me, 15.5);
      _scheduleLoad();
    }
    if (mounted) setState(() {});
  }

  void _scheduleLoad({bool force = false}) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      if (!mounted || !_ready) return;
      final camera = _map.camera;
      unawaited(_shops.load(camera.visibleBounds, camera.zoom, force: force));
    });
  }

  void _recenter() {
    final me = _me;
    if (me == null) {
      showToast(context, 'Noch kein Standort', error: true);
      return;
    }
    HapticFeedback.selectionClick();
    _map.move(me, math.max(_map.camera.zoom, 15.5));
    _scheduleLoad();
  }

  void _openShop(Place place) {
    final me = widget.compass.position;
    showShopSheet(
      context,
      place: place,
      reports: widget.reports,
      distance: me == null ? null : distanceMeters(me.lat, me.lon, place.lat, place.lon),
      unit: widget.compass.unit,
      onCompass: () => widget.onShowInCompass(place),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final accent = resolved(context, AppColors.accent);
    final me = _me;
    return CupertinoPageScaffold(
      child: ListenableBuilder(
        listenable: _shops,
        builder: (context, _) {
          return Stack(
            children: [
              FlutterMap(
                mapController: _map,
                options: MapOptions(
                  backgroundColor: dark ? const Color(0xFF1B1B1D) : const Color(0xFFF2F2F2),
                  initialCenter: me ?? _fallback,
                  initialZoom: me == null ? 13 : 15.5,
                  minZoom: 4,
                  maxZoom: 19,
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                  ),
                  onMapReady: () {
                    _ready = true;
                    _userMoved = me != null;
                    _scheduleLoad();
                  },
                  onPositionChanged: (camera, hasGesture) {
                    if (hasGesture) _userMoved = true;
                    _scheduleLoad();
                  },
                ),
                children: [
                  // OpenStreetMap-Standardkarte (kein Schlüssel nötig, Nutzungsregeln:
                  // eindeutiger User-Agent, Quellenangabe). Im Dunkelmodus abgedunkelt.
                  _maybeDark(
                    dark,
                    TileLayer(
                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'de.schluckspecht.schluckspecht',
                      maxNativeZoom: 19,
                    ),
                  ),
                  MarkerLayer(
                    markers: [
                      for (final place in _shops.places)
                        Marker(
                          point: LatLng(place.lat, place.lon),
                          width: 36,
                          height: 36,
                          child: _ShopPin(
                            place: place,
                            emoji: categoryOfPlace(place, kCategories)?.emoji ?? '🍺',
                            onTap: () => _openShop(place),
                          ),
                        ),
                      if (me != null)
                        Marker(point: me, width: 24, height: 24, child: const _MeDot()),
                    ],
                  ),
                ],
              ),
              // Filter oben
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: 52,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                          children: [
                            for (final c in kCategories)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: _FilterChip(
                                  label: '${c.emoji} ${c.shortLabel}',
                                  selected: _shops.selected.contains(c.id),
                                  accent: accent,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    _shops.toggle(c.id);
                                    _scheduleLoad(force: true);
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: _StatusPill(
                          shops: _shops,
                          onRetry: () => _scheduleLoad(force: true),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Quellenangabe (Pflicht für OpenStreetMap-Kacheln), über der Tab-Leiste
              Positioned(
                left: 12,
                bottom: MediaQuery.paddingOf(context).bottom + 10,
                child: GestureDetector(
                  onTap: () => launchUrl(
                    Uri.https('www.openstreetmap.org', '/copyright'),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: resolved(
                        context,
                        CupertinoColors.secondarySystemGroupedBackground,
                      ).withValues(alpha: 0.85),
                      shape: const StadiumBorder(),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      child: Text(
                        '© OpenStreetMap-Mitwirkende',
                        style: AppText.caption.copyWith(
                          color: resolved(context, AppColors.secondaryLabel),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // Eigener Standort
              Positioned(
                right: 12,
                bottom: MediaQuery.paddingOf(context).bottom + 12,
                child: _RoundButton(
                  icon: CupertinoIcons.location_fill,
                  label: 'Mein Standort',
                  onTap: _recenter,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: selected
                ? accent
                : resolved(context, CupertinoColors.secondarySystemGroupedBackground),
            shape: const StadiumBorder(),
            shadows: const [
              BoxShadow(color: Color(0x26000000), blurRadius: 8, offset: Offset(0, 2)),
            ],
          ),
          child: Text(
            label,
            style: AppText.subheadline.copyWith(
              fontWeight: FontWeight.w600,
              color: selected ? CupertinoColors.white : resolved(context, AppColors.label),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.shops, required this.onRetry});

  final MapShopsController shops;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final (String text, bool busy, VoidCallback? tap) = shops.tooFar
        ? ('Näher ranzoomen, um Läden zu sehen', false, null)
        : shops.loading
        ? ('Suche Läden …', true, null)
        : shops.error != null
        ? ('${shops.error}. Tippen zum Wiederholen', false, onRetry)
        : shops.places.isEmpty
        ? ('Hier nichts gefunden', false, null)
        : ('${shops.places.length} ${shops.places.length == 1 ? 'Laden' : 'Läden'}', false, null);
    return Semantics(
      liveRegion: true,
      child: GestureDetector(
        onTap: tap,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: resolved(
              context,
              CupertinoColors.secondarySystemGroupedBackground,
            ).withValues(alpha: 0.94),
            shape: const StadiumBorder(),
            shadows: const [
              BoxShadow(color: Color(0x26000000), blurRadius: 8, offset: Offset(0, 2)),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (busy) ...[
                  const CupertinoActivityIndicator(radius: 7),
                  const SizedBox(width: 6),
                ],
                Text(text, style: AppText.footnote.copyWith(fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShopPin extends StatelessWidget {
  const _ShopPin({required this.place, required this.emoji, required this.onTap});

  final Place place;
  final String emoji;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: place.name,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: resolved(context, CupertinoColors.systemBackground),
            shape: BoxShape.circle,
            border: Border.all(color: resolved(context, AppColors.accent), width: 2.5),
            boxShadow: const [
              BoxShadow(color: Color(0x40000000), blurRadius: 6, offset: Offset(0, 2)),
            ],
          ),
          child: Text(emoji, style: const TextStyle(fontSize: 17)),
        ),
      ),
    );
  }
}

class _MeDot extends StatelessWidget {
  const _MeDot();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Dein Standort',
      child: Container(
        decoration: BoxDecoration(
          color: resolved(context, CupertinoColors.systemBlue),
          shape: BoxShape.circle,
          border: Border.all(color: CupertinoColors.white, width: 3),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 6)],
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 48,
          height: 48,
          decoration: ShapeDecoration(
            color: resolved(context, CupertinoColors.secondarySystemGroupedBackground),
            shape: continuousCorners(12),
            shadows: const [
              BoxShadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 3)),
            ],
          ),
          child: Icon(icon, color: resolved(context, CupertinoColors.systemBlue)),
        ),
      ),
    );
  }
}

/// Dunkle Karte aus der hellen: invertieren, Farbton um 180° zurückdrehen und etwas
/// abdunkeln (wie CSS `invert(1) hue-rotate(180deg) brightness(0.88)`).
Widget _maybeDark(bool dark, Widget child) {
  if (!dark) return child;
  return ColorFiltered(
    colorFilter: const ColorFilter.matrix(<double>[
      0.505, -1.258, -0.127, 0, 240, //
      -0.375, -0.378, -0.127, 0, 240, //
      -0.375, -1.258, 0.753, 0, 240, //
      0, 0, 0, 1, 0, //
    ]),
    child: child,
  );
}
