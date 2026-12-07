import 'package:material_ui/material_ui.dart';

import 'compass_controller.dart';
import 'services/demo.dart';
import 'services/overpass.dart';
import 'services/sources.dart';
import 'theme.dart';
import 'ui/compass_screen.dart';

class SchluckspechtApp extends StatefulWidget {
  const SchluckspechtApp({super.key, this.controller});

  /// Für Tests; sonst baut die App ihren Controller selbst.
  final CompassController? controller;

  @override
  State<SchluckspechtApp> createState() => _SchluckspechtAppState();
}

class _SchluckspechtAppState extends State<SchluckspechtApp> {
  late final CompassController _controller = widget.controller ?? _createController();
  late final bool _ownsController = widget.controller == null;

  static CompassController _createController() {
    if (kDemoMode) {
      return CompassController(
        locationSource: const DemoLocationSource(),
        headingSource: const DemoHeadingSource(),
        placeSearch: const DemoPlaceSearch(),
        settings: MemorySettingsStore(),
      );
    }
    return CompassController(
      locationSource: const GeolocatorLocationSource(),
      headingSource: const SensorHeadingSource(),
      placeSearch: OverpassClient(),
      settings: PrefsSettingsStore(),
    );
  }

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Schluckspecht',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      themeMode: ThemeMode.dark,
      home: CompassScreen(controller: _controller),
    );
  }
}
