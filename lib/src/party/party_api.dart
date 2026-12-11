import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../backend/backend.dart';

DateTime _time(Object? v) => DateTime.tryParse('$v')?.toLocal() ?? DateTime.now();
double _num(Object? v, [double fallback = 0]) =>
    v is num ? v.toDouble() : double.tryParse('$v') ?? fallback;

class Party {
  const Party({required this.id, required this.code, required this.name, required this.endsAt});

  factory Party.fromJson(Map<String, dynamic> j) => Party(
    id: '${j['id']}',
    code: '${j['code']}',
    name: '${j['name']}',
    endsAt: _time(j['ends_at']),
  );

  final String id;
  final String code;
  final String name;
  final DateTime endsAt;
}

class PartyMember {
  const PartyMember({
    required this.userId,
    required this.displayName,
    required this.color,
    required this.bac,
    required this.limit,
    required this.updatedAt,
    required this.joinedAt,
  });

  factory PartyMember.fromJson(Map<String, dynamic> j) => PartyMember(
    userId: '${j['user_id']}',
    displayName: '${j['display_name']}',
    color: '${j['color']}',
    bac: _num(j['bac']),
    limit: _num(j['bac_limit'], 0.5),
    updatedAt: _time(j['updated_at']),
    joinedAt: _time(j['joined_at']),
  );

  final String userId;
  final String displayName;

  /// Hex wie `#63E6E2`.
  final String color;
  final double bac;
  final double limit;
  final DateTime updatedAt;
  final DateTime joinedAt;
}

class PartyReaction {
  const PartyReaction(this.userId, this.emoji);

  final String userId;
  final String emoji;
}

class PartyPost {
  const PartyPost({
    required this.id,
    required this.userId,
    required this.body,
    required this.imageUrl,
    required this.createdAt,
    required this.reactions,
  });

  final String id;
  final String userId;
  final String? body;
  final String? imageUrl;
  final DateTime createdAt;
  final List<PartyReaction> reactions;
}

/// Alles, was der Party-Bildschirm zeigt.
class PartyState {
  const PartyState({
    required this.uid,
    required this.party,
    required this.members,
    required this.posts,
  });

  final String uid;
  final Party party;
  final List<PartyMember> members;
  final List<PartyPost> posts;
}

/// Zugriff auf den Party-Server. Als Schnittstelle, damit Tests eine Attrappe nutzen.
abstract interface class PartyApi {
  bool get configured;
  Future<Party> create(String name, String displayName, String color);
  Future<Party> join(String code, String displayName, String color);
  Future<void> leave(String partyId);

  /// `null`, wenn die Party nicht mehr existiert oder man nicht (mehr) Mitglied ist.
  Future<PartyState?> load(String partyId);
  Future<void> updateStatus(String partyId, double bac, double limit);
  Future<void> post(String partyId, String? body, Uint8List? jpeg);
  Future<void> react(String partyId, String postId, String emoji, bool on);
  Future<void> deletePost(String postId);

  /// Löscht alles dieses Geräts auf dem Server: Konto, Mitgliedschaften, Posts, Fotos,
  /// Reaktionen und Sortiments-Meldungen.
  Future<void> deleteMyData();

  /// Live-Updates; gibt eine Abmeldefunktion zurück.
  Future<void Function()> subscribe(String partyId, void Function() onChange);
}

class SupabasePartyApi implements PartyApi {
  static const _bucket = 'party-photos';

  /// Signierte Foto-Links samt Ablaufzeit (sie gelten 6 Stunden).
  final Map<String, ({String url, DateTime expires})> _urlCache = {};
  static const _urlLifetime = Duration(hours: 6);

  @override
  bool get configured => backendConfigured;

  Future<T> _guard<T>(Future<T> Function() body) async {
    try {
      return await body();
    } catch (e) {
      throw Backend.friendly(e);
    }
  }

  @override
  Future<Party> create(String name, String displayName, String color) => _guard(() async {
    await Backend.userId();
    final row = await Backend.client.rpc(
      'create_party',
      params: {'p_name': name, 'p_display_name': displayName, 'p_color': color},
    );
    return Party.fromJson(Map<String, dynamic>.from(row as Map));
  });

  @override
  Future<Party> join(String code, String displayName, String color) => _guard(() async {
    await Backend.userId();
    final row = await Backend.client.rpc(
      'join_party',
      params: {'p_code': code, 'p_display_name': displayName, 'p_color': color},
    );
    return Party.fromJson(Map<String, dynamic>.from(row as Map));
  });

  @override
  Future<void> leave(String partyId) => _guard(() async {
    final uid = await Backend.userId();
    await Backend.client.from('party_members').delete().eq('party_id', partyId).eq('user_id', uid);
  });

  @override
  Future<PartyState?> load(String partyId) => _guard(() async {
    final uid = await Backend.userId();
    final db = Backend.client;
    final results = await Future.wait<Object?>([
      db.from('parties').select().eq('id', partyId).maybeSingle(),
      db.from('party_members').select().eq('party_id', partyId).order('joined_at'),
      db
          .from('party_posts')
          .select()
          .eq('party_id', partyId)
          .order('created_at', ascending: false)
          .limit(50),
      db.from('party_reactions').select('post_id, user_id, emoji').eq('party_id', partyId),
    ]);
    final partyRow = results[0] as Map<String, dynamic>?;
    final members = [
      for (final m in results[1] as List) PartyMember.fromJson(Map<String, dynamic>.from(m as Map)),
    ];
    if (partyRow == null || !members.any((m) => m.userId == uid)) return null;
    final postRows = [for (final p in results[2] as List) Map<String, dynamic>.from(p as Map)];
    final reactionRows = [for (final r in results[3] as List) Map<String, dynamic>.from(r as Map)];

    final missing = [
      for (final p in postRows)
        if (p['image_path'] is String && _needsSigning(p['image_path'] as String))
          p['image_path'] as String,
    ];
    if (missing.isNotEmpty) {
      final signed = await db.storage
          .from(_bucket)
          .createSignedUrlsResult(missing, _urlLifetime.inSeconds);
      final expires = DateTime.now().add(_urlLifetime);
      for (final s in signed) {
        if (s is SignedUrlSuccess) _urlCache[s.path] = (url: s.signedUrl, expires: expires);
      }
    }
    return PartyState(
      uid: uid,
      party: Party.fromJson(partyRow),
      members: members,
      posts: [
        for (final p in postRows)
          PartyPost(
            id: '${p['id']}',
            userId: '${p['user_id']}',
            body: p['body'] as String?,
            imageUrl: p['image_path'] is String ? _urlCache[p['image_path']]?.url : null,
            createdAt: _time(p['created_at']),
            reactions: [
              for (final r in reactionRows)
                if (r['post_id'] == p['id']) PartyReaction('${r['user_id']}', '${r['emoji']}'),
            ],
          ),
      ],
    );
  });

  @override
  Future<void> updateStatus(String partyId, double bac, double limit) => _guard(() async {
    final uid = await Backend.userId();
    await Backend.client
        .from('party_members')
        .update({
          'bac': math.min(6, (bac * 100).round() / 100),
          'bac_limit': limit,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('party_id', partyId)
        .eq('user_id', uid);
  });

  @override
  Future<void> post(String partyId, String? body, Uint8List? jpeg) => _guard(() async {
    await Backend.userId();
    final db = Backend.client;
    String? path;
    if (jpeg != null) {
      final rnd = math.Random.secure();
      final name = List.generate(16, (_) => rnd.nextInt(16).toRadixString(16)).join();
      path = '$partyId/$name.jpg';
      await db.storage
          .from(_bucket)
          .uploadBinary(path, jpeg, fileOptions: const FileOptions(contentType: 'image/jpeg'));
    }
    final text = body?.trim();
    await db.from('party_posts').insert({
      'party_id': partyId,
      'body': text == null || text.isEmpty ? null : text,
      'image_path': path,
    });
  });

  @override
  Future<void> react(String partyId, String postId, String emoji, bool on) => _guard(() async {
    final uid = await Backend.userId();
    final db = Backend.client;
    if (on) {
      await db.from('party_reactions').insert({
        'post_id': postId,
        'party_id': partyId,
        'emoji': emoji,
      });
    } else {
      await db
          .from('party_reactions')
          .delete()
          .eq('post_id', postId)
          .eq('user_id', uid)
          .eq('emoji', emoji);
    }
  });

  @override
  Future<void> deletePost(String postId) => _guard(() async {
    final db = Backend.client;
    final row = await db.from('party_posts').select('image_path').eq('id', postId).maybeSingle();
    await db.from('party_posts').delete().eq('id', postId);
    // Das Foto gleich mit entfernen, sonst bliebe es im Speicher liegen.
    final path = row?['image_path'];
    if (path is String) {
      try {
        await db.storage.from(_bucket).remove([path]);
        _urlCache.remove(path);
      } catch (_) {}
    }
  });

  @override
  Future<void> deleteMyData() => _guard(() async {
    final db = Backend.client;
    // Nie angemeldet: Dann liegt auf dem Server auch nichts.
    if (db.auth.currentSession == null) return;
    // Erst die eigenen Fotos (die darf nur die Storage-API löschen), dann das Konto.
    // Was dabei liegen bleibt, räumt der tägliche Job auf dem Server ab.
    try {
      final rows = await db.rpc('my_photo_paths');
      final paths = [for (final p in (rows as List? ?? const [])) '$p'];
      for (var i = 0; i < paths.length; i += 100) {
        await db.storage.from(_bucket).remove(paths.sublist(i, math.min(i + 100, paths.length)));
      }
    } catch (_) {}
    await db.rpc('delete_my_data');
    _urlCache.clear();
    await db.auth.signOut(scope: SignOutScope.local);
  });

  /// Läuft ein Link in der nächsten halben Stunde ab, wird er neu signiert.
  bool _needsSigning(String path) {
    final cached = _urlCache[path];
    return cached == null ||
        cached.expires.isBefore(DateTime.now().add(const Duration(minutes: 30)));
  }

  @override
  Future<void Function()> subscribe(String partyId, void Function() onChange) async {
    final db = Backend.client;
    final channel = db.channel('party:$partyId');
    for (final table in ['party_members', 'party_posts', 'party_reactions']) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'party_id',
          value: partyId,
        ),
        callback: (_) => onChange(),
      );
    }
    channel.subscribe();
    return () => unawaited(db.removeChannel(channel));
  }
}
