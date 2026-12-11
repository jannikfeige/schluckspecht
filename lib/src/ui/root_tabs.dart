import 'dart:async';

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
import 'compass_screen.dart';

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
  final _tabs = CupertinoTabController();
  Timer? _sync;

  @override
  void initState() {
    super.initState();
    unawaited(widget.tracker.load());
    unawaited(widget.party.start());
    widget.tracker.addListener(_syncParty);
    _tabs.addListener(_onTab);
    // Der Promillewert ändert sich mit der Zeit: regelmäßig an die Party melden.
    _sync = Timer.periodic(const Duration(seconds: 30), (_) => _syncParty());
  }

  @override
  void dispose() {
    _sync?.cancel();
    widget.tracker.removeListener(_syncParty);
    _tabs.removeListener(_onTab);
    _tabs.dispose();
    super.dispose();
  }

  void _onTab() {
    widget.party.visible = _tabs.index == AppTab.party.index;
  }

  void _syncParty() {
    final c = widget.tracker.compute();
    if (c != null) unawaited(widget.party.syncStatus(c.bac, c.limit));
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoTabScaffold(
      controller: _tabs,
      tabBar: CupertinoTabBar(
        items: const [
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.compass),
            activeIcon: Icon(CupertinoIcons.compass_fill),
            label: 'Kompass',
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.map),
            activeIcon: Icon(CupertinoIcons.map_fill),
            label: 'Karte',
          ),
          BottomNavigationBarItem(icon: Icon(CupertinoIcons.gauge), label: 'Promille'),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.person_2),
            activeIcon: Icon(CupertinoIcons.person_2_fill),
            label: 'Party',
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.house),
            activeIcon: Icon(CupertinoIcons.house_fill),
            label: 'Heimweg',
          ),
        ],
      ),
      tabBuilder: (context, index) => CupertinoTabView(
        builder: (context) => switch (AppTab.values[index]) {
          AppTab.compass => CompassScreen(controller: widget.compass, reports: widget.reports),
          AppTab.map => MapPage(
            compass: widget.compass,
            search: widget.areaSearch,
            reports: widget.reports,
            onShowInCompass: (place) {
              widget.compass.pin(place);
              _tabs.index = AppTab.compass.index;
            },
          ),
          AppTab.promille => PromillePage(tracker: widget.tracker),
          AppTab.party => PartyPage(party: widget.party),
          AppTab.home => HomewayPage(tracker: widget.tracker),
        },
      ),
    );
  }
}
