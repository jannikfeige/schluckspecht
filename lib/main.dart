import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'src/app.dart';
import 'src/backend/backend.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Ein Kompass ergibt nur im Hochformat Sinn.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  // Server für Party und Sortiments-Meldungen (falls beim Bauen eingerichtet). Nicht
  // darauf warten: Ohne Netz soll die App trotzdem sofort starten.
  unawaited(Backend.init());
  runApp(const SchluckspechtApp());
}
