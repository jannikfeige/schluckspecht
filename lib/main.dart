import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'src/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Ein Kompass ergibt nur im Hochformat Sinn.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const SchluckspechtApp());
}
