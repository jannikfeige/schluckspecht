import 'package:supabase_flutter/supabase_flutter.dart';

/// Server für Party-Modus und Sortiments-Meldungen (Supabase).
///
/// Wird beim Bauen gesetzt: `--dart-define=SUPABASE_URL=… --dart-define=SUPABASE_ANON_KEY=…`
/// (in der CI aus den GitHub-Secrets). Der anon-/publishable-Key ist öffentlich;
/// die Daten schützt Row Level Security. Den service_role-Key nie hier verwenden.
const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const String supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

/// Datenschutzerklärung (liegt im Repo und ist so immer aktuell).
const String privacyUrl =
    'https://github.com/jannikfeige/schluckspecht/blob/main/docs/datenschutz.md';

bool get backendConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

/// Fehler mit verständlicher Meldung für die Oberfläche.
class BackendError implements Exception {
  const BackendError(this.message);

  final String message;

  @override
  String toString() => message;
}

class Backend {
  Backend._();

  static bool _ready = false;
  static Future<void>? _init;

  /// Beim Start aufrufen (ohne zu warten). Ohne Konfiguration passiert nichts.
  static Future<void> init() => _init ??= _initialize();

  static Future<void> _initialize() async {
    if (!backendConfigured) return;
    try {
      await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseAnonKey);
      _ready = true;
    } catch (_) {
      _ready = false;
    }
  }

  static bool get available => _ready;

  static SupabaseClient get client {
    if (!backendConfigured) throw const BackendError('Der Server ist noch nicht eingerichtet.');
    if (!_ready) throw const BackendError('Keine Verbindung zum Server.');
    return Supabase.instance.client;
  }

  /// Anonym angemeldete Nutzer-ID (Freunde brauchen kein Konto).
  static Future<String> userId() async {
    try {
      await init();
      final c = client;
      final session = c.auth.currentSession;
      if (session != null) return session.user.id;
      final res = await c.auth.signInAnonymously();
      final user = res.user;
      if (user == null) throw const BackendError('Anmeldung am Server fehlgeschlagen.');
      return user.id;
    } catch (e) {
      throw friendly(e);
    }
  }

  /// Übersetzt Server- und Netzfehler in kurze deutsche Sätze.
  static BackendError friendly(Object error) {
    if (error is BackendError) return error;
    final msg = error is PostgrestException
        ? error.message
        : error is AuthException
        ? error.message
        : error.toString();
    if (RegExp('Keine laufende Party', caseSensitive: false).hasMatch(msg)) {
      return const BackendError('Zu diesem Code gibt es keine laufende Party.');
    }
    if (RegExp('Party ist voll', caseSensitive: false).hasMatch(msg)) {
      return const BackendError('Die Party ist voll.');
    }
    if (RegExp('Zu viele Meldungen', caseSensitive: false).hasMatch(msg)) {
      return const BackendError('Zu viele Meldungen heute. Morgen geht’s weiter.');
    }
    if (RegExp(r'anonymous.*disabled', caseSensitive: false).hasMatch(msg)) {
      return const BackendError('Der Server erlaubt noch keine anonyme Anmeldung.');
    }
    if (RegExp(
      r'SocketException|Failed host lookup|ClientException|network|timed out',
      caseSensitive: false,
    ).hasMatch(msg)) {
      return const BackendError('Keine Verbindung zum Server.');
    }
    return const BackendError('Das hat nicht geklappt. Versuch es gleich noch einmal.');
  }
}
