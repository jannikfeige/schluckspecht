import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../compass_controller.dart';
import '../map/map_page.dart';
import '../party/party_controller.dart';
import '../party/party_page.dart';
import '../services/overpass.dart';
import '../shops/shop_reports_api.dart';
import '../tracker/tracker_controller.dart';
import '../tracker/ui/homeway_page.dart';
import '../tracker/ui/promille_page.dart';
import '../theme.dart';
import 'compass_screen.dart';
import 'glass.dart';

/// Die fünf Reiter der App.
enum AppTab { compass, map, promille, party, home }

class RootTabs extends StatefulWidget {
  const RootTabs({
    super.key,
    required this.compass,
    required this.tracker,
    required this.party,
    required this.reports,
    required this.areaSearch,
  });

  final CompassController compass;
  final TrackerController tracker;
  final PartyController party;
  final ShopReportsApi reports;
  final PlaceAreaSearch areaSearch;

  @override
  State<RootTabs> createState() => _RootTabsState();
}

class _RootTabsState extends State<RootTabs> {
  int _index = 0;
  final Set<int> _built = {0};
  final List<GlobalKey<NavigatorState>> _navigators = List.generate(
    AppTab.values.length,
    (_) => GlobalKey<NavigatorState>(),
  );
  Timer? _sync;

  @override
  void initState() {
    super.initState();
    unawaited(widget.tracker.load());
    unawaited(widget.party.start());
    widget.tracker.addListener(_syncParty);
    // Der Promillewert ändert sich mit der Zeit: regelmäßig an die Party melden.
    _sync = Timer.periodic(const Duration(seconds: 30), (_) => _syncParty());
  }

  @override
  void dispose() {
    _sync?.cancel();
    widget.tracker.removeListener(_syncParty);
    super.dispose();
  }

  void _select(int index) {
    if (index == _index) {
      // Erneut tippen: zurück zur obersten Ebene des Reiters (wie in iOS).
      _navigators[index].currentState?.popUntil((r) => r.isFirst);
      return;
    }
    setState(() {
      _index = index;
      _built.add(index);
    });
    widget.party.visible = index == AppTab.party.index;
  }

  void _syncParty() {
    final c = widget.tracker.compute();
    if (c != null) unawaited(widget.party.syncStatus(c.bac, c.limit));
  }

  Widget _page(AppTab tab) => switch (tab) {
    AppTab.compass => CompassScreen(controller: widget.compass, reports: widget.reports),
    AppTab.map => MapPage(
      compass: widget.compass,
      search: widget.areaSearch,
      reports: widget.reports,
      onShowInCompass: (place) {
        widget.compass.pin(place);
        _select(AppTab.compass.index);
      },
    ),
    AppTab.promille => PromillePage(tracker: widget.tracker),
    AppTab.party => PartyPage(party: widget.party),
    AppTab.home => HomewayPage(tracker: widget.tracker),
  };

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // Schwebende Tab-Leiste (iOS 26/27): Inhalt läuft darunter durch, bekommt unten aber
    // so viel Rand, dass nichts dauerhaft verdeckt bleibt.
    final barBottom = math.max(media.padding.bottom, 10.0);
    final reserved = barBottom + GlassTabBar.height + 8;
    return CupertinoPageScaffold(
      backgroundColor: AppColors.resolve(AppColors.background, context),
      child: Stack(
        children: [
          MediaQuery(
            data: media.copyWith(padding: media.padding.copyWith(bottom: reserved)),
            child: IndexedStack(
              index: _index,
              children: [
                for (final tab in AppTab.values)
                  _built.contains(tab.index)
                      ? TickerMode(
                          enabled: tab.index == _index,
                          child: CupertinoTabView(
                            navigatorKey: _navigators[tab.index],
                            builder: (_) => _page(tab),
                          ),
                        )
                      : const SizedBox.shrink(),
              ],
            ),
          ),
          Positioned(
            left: 18,
            right: 18,
            bottom: barBottom,
            child: GlassTabBar(index: _index, onSelect: _select),
          ),
        ],
      ),
    );
  }
}

/// Schwebende Tab-Leiste aus Liquid Glass. Der gewählte Reiter bekommt eine Linse und ein
/// gefülltes Symbol in der Akzentfarbe; die übrigen bleiben einfarbig (HIG „Tab bars“).
class GlassTabBar extends StatelessWidget {
  const GlassTabBar({super.key, required this.index, required this.onSelect});

  static const double height = 62;

  final int index;
  final ValueChanged<int> onSelect;

  static const _items = [
    (CupertinoIcons.compass, CupertinoIcons.compass_fill, 'Kompass'),
    (CupertinoIcons.map, CupertinoIcons.map_fill, 'Karte'),
    (CupertinoIcons.gauge, CupertinoIcons.gauge, 'Promille'),
    (CupertinoIcons.person_2, CupertinoIcons.person_2_fill, 'Party'),
    (CupertinoIcons.house, CupertinoIcons.house_fill, 'Heimweg'),
  ];

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.resolve(AppColors.accent, context);
    final label = AppColors.resolve(AppColors.label, context);
    final lens = AppColors.resolve(AppColors.fill, context);
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Glass(
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth / _items.length;
                return Stack(
                  children: [
                    // Die Linse wandert zum gewählten Reiter.
                    AnimatedPositioned(
                      duration: still ? Duration.zero : const Duration(milliseconds: 320),
                      curve: Curves.easeOutBack,
                      left: w * index,
                      top: 0,
                      bottom: 0,
                      width: w,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(color: lens, shape: const StadiumBorder()),
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < _items.length; i++)
                          Expanded(
                            child: Semantics(
                              button: true,
                              selected: i == index,
                              label: _items[i].$3,
                              excludeSemantics: true,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => onSelect(i),
                                child: MediaQuery.withClampedTextScaling(
                                  maxScaleFactor: 1.15,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        i == index ? _items[i].$2 : _items[i].$1,
                                        size: 23,
                                        color: i == index ? accent : label,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _items[i].$3,
                                        maxLines: 1,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: i == index ? accent : label,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
