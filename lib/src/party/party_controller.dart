import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../backend/backend.dart';
import 'party_api.dart';

const List<String> kPartyColors = [
  '#63E6E2',
  '#FF9F0A',
  '#64D2FF',
  '#FF375F',
  '#BF5AF2',
  '#FFD60A',
  '#30D158',
];
const List<String> kPartyEmojis = ['🍻', '😂', '💧', '❤️'];

enum PartyStatus { idle, loading, ready, error }

/// Was lokal über die Party gemerkt wird (Name und Farbe auch ohne Party).
class PartyLocal {
  const PartyLocal({
    this.partyId,
    this.code,
    this.displayName = '',
    this.color = '#63E6E2',
    this.consent = false,
  });

  final String? partyId;
  final String? code;
  final String displayName;
  final String color;

  /// Hat zugestimmt, dass Spitzname, geschätzter Wert, Limit und Posts mit der Gruppe geteilt
  /// und auf dem Server gespeichert werden.
  final bool consent;

  Map<String, Object?> toJson() => {
    'partyId': partyId,
    'code': code,
    'displayName': displayName,
    'color': color,
    'consent': consent,
  };

  static PartyLocal fromJson(Object? json) {
    if (json is! Map) return const PartyLocal();
    return PartyLocal(
      partyId: json['partyId'] as String?,
      code: json['code'] as String?,
      displayName: '${json['displayName'] ?? ''}',
      color: kPartyColors.contains(json['color']) ? json['color'] as String : kPartyColors.first,
      consent: json['consent'] == true,
    );
  }
}

abstract interface class PartyLocalStore {
  Future<PartyLocal> load();
  Future<void> save(PartyLocal local);
}

class PrefsPartyLocalStore implements PartyLocalStore {
  SharedPreferencesAsync? _lazy;

  // Erst beim Zugriff anlegen: wirft ohne Plattform-Plugin (Tests).
  SharedPreferencesAsync get _prefs => _lazy ??= SharedPreferencesAsync();
  static const _key = 'party:v1';

  @override
  Future<PartyLocal> load() async {
    try {
      final text = await _prefs.getString(_key);
      return PartyLocal.fromJson(text == null ? null : jsonDecode(text));
    } catch (_) {
      return const PartyLocal();
    }
  }

  @override
  Future<void> save(PartyLocal local) async {
    try {
      await _prefs.setString(_key, jsonEncode(local.toJson()));
    } catch (_) {}
  }
}

class MemoryPartyLocalStore implements PartyLocalStore {
  PartyLocal value = const PartyLocal();

  @override
  Future<PartyLocal> load() async => value;

  @override
  Future<void> save(PartyLocal local) async => value = local;
}

/// Party-Modus: gemeinsam tracken, Feed mit Fotos und Reaktionen.
class PartyController extends ChangeNotifier {
  PartyController({required this.api, PartyLocalStore? store, DateTime Function()? clock})
    : store = store ?? PrefsPartyLocalStore(),
      _clock = clock ?? DateTime.now;

  final PartyApi api;
  final PartyLocalStore store;
  final DateTime Function() _clock;

  PartyLocal _local = const PartyLocal();
  PartyState? _data;
  PartyStatus _status = PartyStatus.idle;
  String? _error;
  bool _busy = false;
  bool _disposed = false;
  bool _started = false;
  bool _visible = false;

  void Function()? _unsubscribe;
  Timer? _reloadTimer;
  Timer? _pollTimer;
  ({double bac, double limit, DateTime at})? _lastSent;

  PartyLocal get local => _local;
  PartyState? get data => _data;
  PartyStatus get status => _status;
  String? get error => _error;
  bool get busy => _busy;
  bool get configured => api.configured;
  bool get inParty => _local.partyId != null;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _local = await store.load();
    _notify();
    await connect();
  }

  /// Party-Reiter sichtbar: dann alle 20 s nachladen (zusätzlich zu Live-Updates).
  set visible(bool value) {
    _visible = value;
    if (value) unawaited(reload());
  }

  Future<void> connect() async {
    final id = _local.partyId;
    if (id == null || !api.configured) return;
    _status = _data != null ? PartyStatus.ready : PartyStatus.loading;
    _notify();
    try {
      final loaded = await api.load(id);
      if (_disposed) return;
      if (loaded == null || loaded.party.endsAt.isBefore(_clock())) {
        _disconnect();
        _local = PartyLocal(displayName: _local.displayName, color: _local.color);
        await store.save(_local);
        _data = null;
        _status = PartyStatus.idle;
        _error = 'Die Party ist vorbei.';
        _notify();
        return;
      }
      _data = loaded;
      _status = PartyStatus.ready;
      _error = null;
      _unsubscribe ??= await api.subscribe(id, _scheduleReload);
      _pollTimer ??= Timer.periodic(const Duration(seconds: 20), (_) {
        if (_visible) unawaited(reload());
      });
    } catch (e) {
      _status = _data != null ? PartyStatus.ready : PartyStatus.error;
      _error = '$e';
    }
    _notify();
  }

  void _scheduleReload() {
    _reloadTimer?.cancel();
    _reloadTimer = Timer(const Duration(milliseconds: 250), () => unawaited(reload()));
  }

  Future<void> reload() async {
    final id = _local.partyId;
    if (id == null || !api.configured) return;
    try {
      // Nach einem gescheiterten Start fehlen Live-Updates noch: dann richtig verbinden.
      if (_unsubscribe == null || _pollTimer == null) {
        await connect();
        return;
      }
      final loaded = await api.load(id);
      if (_disposed) return;
      if (loaded != null) {
        _data = loaded;
        _status = PartyStatus.ready;
        _notify();
      } else {
        await connect();
      }
    } catch (_) {
      // Nächster Versuch beim nächsten Ereignis.
    }
  }

  void _disconnect() {
    _unsubscribe?.call();
    _unsubscribe = null;
    _pollTimer?.cancel();
    _pollTimer = null;
    _reloadTimer?.cancel();
  }

  /// Eigenen Stand teilen; gedrosselt, damit nicht jede halbe Minute geschrieben wird.
  Future<void> syncStatus(double bac, double limit) async {
    final id = _local.partyId;
    if (id == null || !api.configured || _status != PartyStatus.ready) return;
    final now = _clock();
    final last = _lastSent;
    if (last != null) {
      final changed = (bac - last.bac).abs() >= 0.01 || limit != last.limit;
      final since = now.difference(last.at);
      if (!changed && since < const Duration(minutes: 5)) return;
      if (since < const Duration(seconds: 15) &&
          (bac - last.bac).abs() < 0.05 &&
          limit == last.limit) {
        return;
      }
    }
    _lastSent = (bac: bac, limit: limit, at: now);
    try {
      await api.updateStatus(id, bac, limit);
    } catch (_) {
      _lastSent = null;
    }
  }

  /// Party starten ([code] == null) oder beitreten. Wirft [BackendError].
  Future<void> startOrJoin({
    String? code,
    required String name,
    required String displayName,
    required String color,
  }) async {
    if (_busy) return;
    _busy = true;
    _notify();
    try {
      final party = code == null
          ? await api.create(name, displayName, color)
          : await api.join(code, displayName, color);
      _disconnect();
      _local = PartyLocal(
        partyId: party.id,
        code: party.code,
        displayName: displayName,
        color: color,
        consent: _local.consent,
      );
      await store.save(_local);
      _data = null;
      _lastSent = null;
      _error = null;
      await connect();
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<void> leave() async {
    final id = _local.partyId;
    if (id == null) return;
    try {
      await api.leave(id);
    } catch (_) {
      // Lokal trotzdem verlassen.
    }
    _disconnect();
    _local = PartyLocal(
      displayName: _local.displayName,
      color: _local.color,
      consent: _local.consent,
    );
    await store.save(_local);
    _data = null;
    _status = PartyStatus.idle;
    _error = null;
    _notify();
  }

  Future<void> acceptConsent() async {
    _local = PartyLocal(
      partyId: _local.partyId,
      code: _local.code,
      displayName: _local.displayName,
      color: _local.color,
      consent: true,
    );
    await store.save(_local);
    _notify();
  }

  /// Löscht alles auf dem Server und vergisst die Party samt Zustimmung.
  /// Spitzname und Farbe bleiben (die liegen nur auf dem Gerät).
  Future<void> deleteMyData() async {
    if (_busy) return;
    _busy = true;
    _notify();
    try {
      await api.deleteMyData();
      _disconnect();
      _local = PartyLocal(displayName: _local.displayName, color: _local.color);
      await store.save(_local);
      _data = null;
      _lastSent = null;
      _status = PartyStatus.idle;
      _error = null;
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<void> post(String? body, Uint8List? jpeg) async {
    final id = _local.partyId;
    if (id == null || _busy) return;
    _busy = true;
    _notify();
    try {
      await api.post(id, body, jpeg);
      await reload();
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<void> react(String postId, String emoji, bool on) async {
    final id = _local.partyId;
    if (id == null) return;
    try {
      await api.react(id, postId, emoji, on);
    } finally {
      await reload();
    }
  }

  Future<void> deletePost(String postId) async {
    await api.deletePost(postId);
    await reload();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _disconnect();
    super.dispose();
  }
}
