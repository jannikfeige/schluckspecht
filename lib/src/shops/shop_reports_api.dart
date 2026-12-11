import '../backend/backend.dart';
import 'assortment.dart';

/// Eine Community-Meldung: „Gibt's hier, kostet so viel“.
class ShopReport {
  const ShopReport({
    required this.id,
    required this.kind,
    required this.product,
    required this.priceCents,
    required this.createdAt,
    required this.confirms,
    required this.disputes,
    required this.mine,
    required this.myVote,
  });

  final String id;
  final DrinkKind kind;
  final String product;
  final int? priceCents;
  final DateTime createdAt;

  /// „Gibt's noch“ bzw. „Stimmt nicht“.
  final int confirms;
  final int disputes;

  /// Selbst gemeldet.
  final bool mine;

  /// Eigene Stimme: 1, -1 oder 0.
  final int myVote;

  String? get priceLabel {
    final p = priceCents;
    if (p == null) return null;
    final euros = p ~/ 100;
    final cents = (p % 100).toString().padLeft(2, '0');
    return '$euros,$cents €';
  }
}

/// Zugriff auf die Sortiments-Meldungen. Schnittstelle für Tests.
abstract interface class ShopReportsApi {
  bool get configured;
  Future<List<ShopReport>> load(String osmId);
  Future<void> add(String osmId, DrinkKind kind, String product, int? priceCents);

  /// [vote]: 1 = gibt's, -1 = stimmt nicht, 0 = Stimme zurücknehmen.
  Future<void> vote(String reportId, int vote);
  Future<void> delete(String reportId);
}

/// Preis aus Eingabe wie „1,49“, „1.49 €“ oder „2“. `null` bei leer/ungültig.
int? parsePriceCents(String input) {
  final cleaned = input.replaceAll('€', '').replaceAll(' ', '').replaceAll(',', '.').trim();
  if (cleaned.isEmpty) return null;
  final value = double.tryParse(cleaned);
  if (value == null || value <= 0 || value > 1000) return null;
  return (value * 100).round();
}

class SupabaseShopReportsApi implements ShopReportsApi {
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
  Future<List<ShopReport>> load(String osmId) => _guard(() async {
    final uid = await Backend.userId();
    final db = Backend.client;
    final rows = await db
        .from('shop_report_summary')
        .select()
        .eq('osm_id', osmId)
        .order('confirms', ascending: false)
        .order('created_at', ascending: false)
        .limit(60);
    final ids = [for (final r in rows) '${r['id']}'];
    final votes = <String, int>{};
    if (ids.isNotEmpty) {
      final mine = await db
          .from('shop_report_votes')
          .select('report_id, vote')
          .eq('user_id', uid)
          .inFilter('report_id', ids);
      for (final v in mine) {
        votes['${v['report_id']}'] = (v['vote'] as num).toInt();
      }
    }
    return [
      for (final r in rows)
        ShopReport(
          id: '${r['id']}',
          kind: DrinkKind.byName(r['kind'] as String?) ?? DrinkKind.other,
          product: '${r['product']}',
          priceCents: (r['price_cents'] as num?)?.toInt(),
          createdAt: DateTime.tryParse('${r['created_at']}')?.toLocal() ?? DateTime.now(),
          confirms: (r['confirms'] as num?)?.toInt() ?? 0,
          disputes: (r['disputes'] as num?)?.toInt() ?? 0,
          mine: r['user_id'] == uid,
          myVote: votes['${r['id']}'] ?? 0,
        ),
    ];
  });

  @override
  Future<void> add(String osmId, DrinkKind kind, String product, int? priceCents) =>
      _guard(() async {
        await Backend.userId();
        await Backend.client.from('shop_reports').insert({
          'osm_id': osmId,
          'kind': kind.name,
          'product': product.trim(),
          'price_cents': priceCents,
        });
      });

  @override
  Future<void> vote(String reportId, int vote) => _guard(() async {
    final uid = await Backend.userId();
    final db = Backend.client;
    if (vote == 0) {
      await db.from('shop_report_votes').delete().eq('report_id', reportId).eq('user_id', uid);
    } else {
      await db.from('shop_report_votes').upsert({
        'report_id': reportId,
        'user_id': uid,
        'vote': vote,
      }, onConflict: 'report_id,user_id');
    }
  });

  @override
  Future<void> delete(String reportId) => _guard(() async {
    await Backend.client.from('shop_reports').delete().eq('id', reportId);
  });
}
