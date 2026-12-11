import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import 'calc.dart';

const int _hourMs = 60 * 60 * 1000;

String newId() {
  final r = math.Random.secure();
  return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

double? _num(Object? v) => v is num ? v.toDouble() : null;

/// Profil für die Rechnung und den Heimweg.
class TrackerProfile {
  const TrackerProfile({
    required this.sex,
    required this.weight,
    this.height,
    this.age,
    this.limit = 0.5,
    this.homeAddress = '',
    this.contactName = '',
    this.contactPhone = '',
  });

  final Sex sex;
  final double weight;
  final double? height;
  final double? age;

  /// Eigenes Limit in ‰.
  final double limit;
  final String homeAddress;
  final String contactName;
  final String contactPhone;

  BodyProfile get body => BodyProfile(sex: sex, weight: weight, height: height, age: age);

  Map<String, Object?> toJson() => {
    'sex': sex.name,
    'weight': weight,
    'height': height,
    'age': age,
    'limit': limit,
    'homeAddress': homeAddress,
    'contactName': contactName,
    'contactPhone': contactPhone,
  };

  static TrackerProfile? fromJson(Object? json) {
    if (json is! Map) return null;
    final weight = _num(json['weight']);
    if (weight == null) return null;
    return TrackerProfile(
      sex: json['sex'] == 'female' ? Sex.female : Sex.male,
      weight: weight,
      height: _num(json['height']),
      age: _num(json['age']),
      limit: _num(json['limit']) ?? 0.5,
      homeAddress: '${json['homeAddress'] ?? ''}',
      contactName: '${json['contactName'] ?? ''}',
      contactPhone: '${json['contactPhone'] ?? ''}',
    );
  }
}

/// Ein eingetragenes Getränk.
class DrinkEntry {
  const DrinkEntry({
    required this.id,
    required this.drinkId,
    required this.name,
    required this.size,
    required this.ml,
    required this.abv,
    required this.start,
    required this.end,
  });

  final String id;
  final String drinkId;
  final String name;
  final String size;
  final double ml;
  final double abv;
  final int start;
  final int end;

  bool get isWater => abv <= 0;

  DrinkIntake get intake => DrinkIntake(start: start, end: end, ml: ml, abv: abv);

  Map<String, Object?> toJson() => {
    'id': id,
    'drinkId': drinkId,
    'name': name,
    'size': size,
    'ml': ml,
    'abv': abv,
    'start': start,
    'end': end,
  };

  static DrinkEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final ml = _num(json['ml']);
    final abv = _num(json['abv']);
    final start = json['start'];
    final end = json['end'];
    if (ml == null || abv == null || start is! int || end is! int) return null;
    return DrinkEntry(
      id: '${json['id'] ?? newId()}',
      drinkId: '${json['drinkId'] ?? 'beer'}',
      name: '${json['name'] ?? 'Getränk'}',
      size: '${json['size'] ?? ''}',
      ml: ml,
      abv: abv,
      start: start,
      end: end,
    );
  }
}

/// Der laufende Abend.
class Evening {
  Evening({required this.id, required this.startedAt, List<DrinkEntry>? drinks})
    : drinks = drinks ?? [];

  factory Evening.start(int now) => Evening(id: newId(), startedAt: now);

  final String id;
  final int startedAt;
  final List<DrinkEntry> drinks;
  bool alertWarn = false;
  bool alertOver = false;

  Map<String, Object?> toJson() => {
    'id': id,
    'startedAt': startedAt,
    'drinks': [for (final d in drinks) d.toJson()],
    'alerts': {'warn': alertWarn, 'over': alertOver},
  };

  static Evening? fromJson(Object? json) {
    if (json is! Map || json['startedAt'] is! int) return null;
    final e = Evening(
      id: '${json['id'] ?? newId()}',
      startedAt: json['startedAt'] as int,
      drinks: [
        for (final d in (json['drinks'] is List ? json['drinks'] as List : const []))
          ?DrinkEntry.fromJson(d),
      ],
    );
    final alerts = json['alerts'];
    if (alerts is Map) {
      e.alertWarn = alerts['warn'] == true;
      e.alertOver = alerts['over'] == true;
    }
    return e;
  }
}

/// Ein beendeter Abend im Verlauf.
class ArchivedEvening {
  const ArchivedEvening({
    required this.id,
    required this.startedAt,
    required this.endedAt,
    required this.peak,
    required this.drinks,
    required this.water,
  });

  final String id;
  final int startedAt;
  final int endedAt;
  final double peak;
  final int drinks;
  final int water;

  Map<String, Object?> toJson() => {
    'id': id,
    'startedAt': startedAt,
    'endedAt': endedAt,
    'peak': peak,
    'drinks': drinks,
    'water': water,
  };

  static ArchivedEvening? fromJson(Object? json) {
    if (json is! Map || json['startedAt'] is! int) return null;
    return ArchivedEvening(
      id: '${json['id'] ?? newId()}',
      startedAt: json['startedAt'] as int,
      endedAt: json['endedAt'] is int ? json['endedAt'] as int : json['startedAt'] as int,
      peak: _num(json['peak']) ?? 0,
      drinks: json['drinks'] is int ? json['drinks'] as int : 0,
      water: json['water'] is int ? json['water'] as int : 0,
    );
  }
}

/// Alles, was der Tracker speichert.
class TrackerData {
  TrackerData({this.profile, required this.evening, List<ArchivedEvening>? archive})
    : archive = archive ?? [];

  TrackerProfile? profile;
  Evening evening;
  final List<ArchivedEvening> archive;

  static const int maxArchive = 60;

  /// Ein Abend, dessen letztes Getränk mehr als 12 Stunden her ist, ist vorbei.
  /// Gibt `true` zurück, wenn sich etwas geändert hat.
  bool rollOver(int now) {
    final drinks = evening.drinks;
    if (drinks.isNotEmpty) {
      final last = drinks.map((d) => d.end).reduce(math.max);
      if (now - last > 12 * _hourMs) {
        final p = profile;
        final peak = p == null
            ? 0.0
            : simulate([for (final d in drinks) d.intake], p.body, until: last).maxBac;
        archiveEvening(endedAt: last, peak: peak, now: now);
        return true;
      }
    } else if (now - evening.startedAt > 12 * _hourMs) {
      evening = Evening.start(now);
      return true;
    }
    return false;
  }

  void archiveEvening({required int endedAt, required double peak, required int now}) {
    archive.add(
      ArchivedEvening(
        id: evening.id,
        startedAt: evening.startedAt,
        endedAt: endedAt,
        peak: (peak * 100).round() / 100,
        drinks: evening.drinks.where((d) => !d.isWater).length,
        water: evening.drinks.where((d) => d.isWater).length,
      ),
    );
    if (archive.length > maxArchive) archive.removeRange(0, archive.length - maxArchive);
    evening = Evening.start(now);
  }

  String encode() => jsonEncode({
    'profile': profile?.toJson(),
    'evening': evening.toJson(),
    'archive': [for (final a in archive) a.toJson()],
  });

  static TrackerData decode(String? text, int now) {
    Object? json;
    try {
      json = text == null ? null : jsonDecode(text);
    } catch (_) {
      json = null;
    }
    if (json is! Map) return TrackerData(evening: Evening.start(now));
    return TrackerData(
      profile: TrackerProfile.fromJson(json['profile']),
      evening: Evening.fromJson(json['evening']) ?? Evening.start(now),
      archive: [
        for (final a in (json['archive'] is List ? json['archive'] as List : const []))
          ?ArchivedEvening.fromJson(a),
      ],
    );
  }
}

/// Wo der Tracker seine Daten ablegt (nur auf dem Gerät).
abstract interface class TrackerStorage {
  Future<String?> load();
  Future<void> save(String data);
}

class PrefsTrackerStorage implements TrackerStorage {
  PrefsTrackerStorage({SharedPreferencesAsync? prefs}) : _injected = prefs;

  final SharedPreferencesAsync? _injected;
  SharedPreferencesAsync? _lazy;

  // Erst beim Zugriff anlegen: wirft ohne Plattform-Plugin (Tests).
  SharedPreferencesAsync get _prefs => _injected ?? (_lazy ??= SharedPreferencesAsync());
  static const _key = 'tracker:v1';

  @override
  Future<String?> load() async {
    try {
      return await _prefs.getString(_key);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(String data) async {
    try {
      await _prefs.setString(_key, data);
    } catch (_) {}
  }
}

class MemoryTrackerStorage implements TrackerStorage {
  MemoryTrackerStorage([this.data]);

  String? data;

  @override
  Future<String?> load() async => data;

  @override
  Future<void> save(String value) async => data = value;
}
