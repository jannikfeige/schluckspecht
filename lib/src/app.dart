import 'package:cupertino_ui/cupertino_ui.dart';

import 'compass_controller.dart';
import 'services/demo.dart';
import 'services/overpass.dart';
import 'services/sources.dart';
import 'theme.dart';
import 'party/party_api.dart';
import 'party/party_controller.dart';
import 'services/demo_backend.dart';
import 'shops/shop_reports_api.dart';
import 'tracker/tracker_controller.dart';
import 'tracker/tracker_model.dart';
import 'ui/root_tabs.dart';

class SchluckspechtApp extends StatefulWidget {
  const SchluckspechtApp({
    super.key,
    this.controller,
    this.tracker,
    this.party,
    this.reports,
    this.areaSearch,
  });

  /// Für Tests; sonst baut die App alles selbst.
  final CompassController? controller;
  final TrackerController? tracker;
  final PartyController? party;
  final ShopReportsApi? reports;
  final PlaceAreaSearch? areaSearch;

  @override
  State<SchluckspechtApp> createState() => _SchluckspechtAppState();
}

class _SchluckspechtAppState extends State<SchluckspechtApp> {
  late final OverpassClient _overpass = OverpassClient();
  late final CompassController _controller = widget.controller ?? _createController();
  late final TrackerController _tracker =
      widget.tracker ??
      TrackerController(storage: kDemoMode ? demoTrackerStorage() : PrefsTrackerStorage());
  late final PartyController _party =
      widget.party ??
      PartyController(
        api: kDemoMode ? DemoPartyApi(joined: true) : SupabasePartyApi(),
        store: kDemoMode
            ? (MemoryPartyLocalStore()
                ..value = const PartyLocal(
                  partyId: 'demo',
                  code: 'K7Q2MX',
                  displayName: 'Jannik',
                  color: '#63E6E2',
                ))
            : PrefsPartyLocalStore(),
      );
  late final ShopReportsApi _reports =
      widget.reports ?? (kDemoMode ? DemoShopReportsApi() : SupabaseShopReportsApi());
  late final PlaceAreaSearch _areaSearch =
      widget.areaSearch ?? (kDemoMode ? const DemoPlaceSearch() : _overpass);

  CompassController _createController() {
    if (kDemoMode) {
      return CompassController(
        locationSource: const DemoLocationSource(),
        headingSource: const DemoHeadingSource(),
        placeSearch: const DemoPlaceSearch(),
        settings: MemorySettingsStore(),
      );
    }
    return CompassController(
      locationSource: GeolocatorLocationSource(),
      headingSource: const SensorHeadingSource(),
      placeSearch: _overpass,
      settings: PrefsSettingsStore(),
    );
  }

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    if (widget.tracker == null) _tracker.dispose();
    if (widget.party == null) _party.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Hell oder dunkel folgt der Systemeinstellung.
    return CupertinoApp(
      title: 'Schluckspecht',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      // Große Systemschrift ja, aber gedeckelt – sonst bleibt für den Kompass kein Platz.
      builder: (context, child) =>
          MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child!),
      home: RootTabs(
        compass: _controller,
        tracker: _tracker,
        party: _party,
        reports: _reports,
        areaSearch: _areaSearch,
      ),
    );
  }
}
