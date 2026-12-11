import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../geo.dart';
import '../models/place.dart';
import '../theme.dart';
import '../tracker/ui/sheets.dart';
import '../ui/common.dart';
import 'assortment.dart';
import 'shop_reports_api.dart';

/// Öffnet die Route zum Ort in Apple Karten bzw. Google Maps (zu Fuß).
Future<bool> openRoute(Place place) async {
  final lat = place.lat.toStringAsFixed(6);
  final lon = place.lon.toStringAsFixed(6);
  final uri = defaultTargetPlatform == TargetPlatform.iOS
      ? Uri.https('maps.apple.com', '/', {'daddr': '$lat,$lon', 'dirflg': 'w'})
      : Uri.https('www.google.com', '/maps/dir/', {
          'api': '1',
          'destination': '$lat,$lon',
          'travelmode': 'walking',
        });
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// Laden-Details: Öffnungszeiten, Sortiment (OSM, typisch, Community), Route, Kompass.
Future<void> showShopSheet(
  BuildContext context, {
  required Place place,
  required ShopReportsApi reports,
  double? distance,
  DistanceUnit unit = DistanceUnit.metric,
  VoidCallback? onCompass,
}) {
  return showCupertinoSheet<void>(
    context: context,
    scrollableBuilder: (context, controller) => _ShopSheet(
      place: place,
      reports: reports,
      distance: distance,
      unit: unit,
      onCompass: onCompass,
      scrollController: controller,
    ),
  );
}

class _ShopSheet extends StatefulWidget {
  const _ShopSheet({
    required this.place,
    required this.reports,
    required this.distance,
    required this.unit,
    required this.onCompass,
    required this.scrollController,
  });

  final Place place;
  final ShopReportsApi reports;
  final double? distance;
  final DistanceUnit unit;
  final VoidCallback? onCompass;
  final ScrollController scrollController;

  @override
  State<_ShopSheet> createState() => _ShopSheetState();
}

class _ShopSheetState extends State<_ShopSheet> {
  List<ShopReport>? _reports;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    if (widget.reports.configured) unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.reports.load(widget.place.id);
      if (mounted) setState(() => _reports = list);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _report() async {
    final result = await showCupertinoSheet<_ReportForm>(
      context: context,
      scrollableBuilder: (context, controller) =>
          _ReportSheet(placeName: widget.place.name, scrollController: controller),
    );
    if (result == null || !mounted) return;
    try {
      await widget.reports.add(widget.place.id, result.kind, result.product, result.priceCents);
      if (!mounted) return;
      HapticFeedback.lightImpact();
      showToast(context, 'Danke für die Meldung');
      await _load();
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  Future<void> _vote(ShopReport r, int vote) async {
    HapticFeedback.selectionClick();
    try {
      await widget.reports.vote(r.id, r.myVote == vote ? 0 : vote);
      await _load();
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  Future<void> _delete(ShopReport r) async {
    if (!await confirmDialog(
      context,
      title: 'Meldung löschen?',
      confirm: 'Löschen',
      destructive: true,
    )) {
      return;
    }
    try {
      await widget.reports.delete(r.id);
      await _load();
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  Future<void> _editOsm() async {
    final parts = widget.place.id.split('/');
    final uri = Uri.https('www.openstreetmap.org', '/edit', {parts.first: parts.last});
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final place = widget.place;
    final osm = OsmAssortment.fromPlace(place);
    final typical = TypicalAssortment.forPlace(place);
    final secondary = resolved(context, AppColors.secondaryLabel);
    final distance = widget.distance;
    final meta = [
      place.kindLabel,
      if (distance != null)
        () {
          final f = formatDistance(distance, widget.unit);
          return '${f.value} ${f.unit} entfernt';
        }(),
    ].join(', ');

    return CupertinoPageScaffold(
      backgroundColor: resolved(context, CupertinoColors.systemGroupedBackground),
      navigationBar: CupertinoNavigationBar(
        automaticallyImplyLeading: false,
        backgroundColor: resolved(context, CupertinoColors.systemGroupedBackground),
        border: null,
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fertig', style: TextStyle(fontWeight: FontWeight.w600)),
        ),
      ),
      child: ListView(
        controller: widget.scrollController,
        padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.paddingOf(context).bottom + 24),
        children: [
          Text(place.name, style: AppText.title2),
          const SizedBox(height: 2),
          Text(meta, style: AppText.subheadline.copyWith(color: secondary)),
          if (place.address != null) ...[
            const SizedBox(height: 2),
            Text(place.address!, style: AppText.footnote.copyWith(color: secondary)),
          ],
          if (place.openingHours != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(CupertinoIcons.clock, size: 14, color: secondary),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    place.openingHours!,
                    style: AppText.footnote.copyWith(color: secondary),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: CupertinoButton.filled(
                  sizeStyle: CupertinoButtonSize.medium,
                  onPressed: () async {
                    if (!await openRoute(place) && context.mounted) {
                      showToast(context, 'Karten-App nicht verfügbar', error: true);
                    }
                  },
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(CupertinoIcons.location_fill, size: 16),
                      SizedBox(width: 6),
                      Text('Route'),
                    ],
                  ),
                ),
              ),
              if (widget.onCompass != null) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: CupertinoButton.tinted(
                    sizeStyle: CupertinoButtonSize.medium,
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onCompass!();
                    },
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(CupertinoIcons.compass, size: 18),
                        SizedBox(width: 6),
                        Text('Kompass'),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          GroupHeader(
            'Von der Community',
            trailing: widget.reports.configured
                ? CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 24),
                    onPressed: _report,
                    child: const Text('Melden'),
                  )
                : null,
          ),
          ..._community(context),
          const GroupHeader('Laut OpenStreetMap'),
          GroupCard(
            padding: const EdgeInsets.all(12),
            child: osm.isEmpty
                ? Text(
                    'Hier ist noch kein Sortiment eingetragen.',
                    style: AppText.subheadline.copyWith(color: secondary),
                  )
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final k in osm.kinds) _Pill('${k.emoji} ${k.label}'),
                      for (final b in osm.brands) _Pill(b),
                      for (final n in osm.notes) _Pill(n),
                    ],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: CupertinoButton(
              padding: EdgeInsets.zero,
              alignment: Alignment.centerLeft,
              onPressed: _editOsm,
              child: const Text('In OpenStreetMap ergänzen', style: TextStyle(fontSize: 13)),
            ),
          ),
          GroupHeader('Typisch für ${place.kindLabel}'),
          GroupCard(
            child: Column(
              children: [
                for (var i = 0; i < typical.items.length; i++) ...[
                  if (i > 0) const RowDivider(indent: 50),
                  CupertinoListTile(
                    leading: Text(typical.items[i].$1.emoji, style: const TextStyle(fontSize: 22)),
                    title: Text(typical.items[i].$1.label),
                    subtitle: Text(typical.items[i].$2),
                  ),
                ],
              ],
            ),
          ),
          GroupFooter('${typical.summary}. Faustregel, kein echter Bestand.'),
        ],
      ),
    );
  }

  List<Widget> _community(BuildContext context) {
    final secondary = resolved(context, AppColors.secondaryLabel);
    if (!widget.reports.configured) {
      return const [
        GroupFooter(
          'Meldungen von anderen brauchen den Schluckspecht-Server. Der ist noch nicht eingerichtet.',
        ),
      ];
    }
    if (_reports == null && _loading) {
      return const [SizedBox(height: 60, child: Center(child: CupertinoActivityIndicator()))];
    }
    if (_error != null) {
      return [
        GroupCard(
          child: CupertinoListTile(
            title: Text(_error!, style: AppText.subheadline.copyWith(color: secondary)),
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: _load,
              child: const Text('Erneut'),
            ),
          ),
        ),
      ];
    }
    final list = _reports ?? const [];
    if (list.isEmpty) {
      return [
        GroupCard(
          child: CupertinoListTile(
            leading: const Icon(CupertinoIcons.plus_circle_fill),
            title: const Text('Als Erstes melden, was es hier gibt'),
            subtitle: const Text('Produkt und gern den Preis'),
            onTap: _report,
          ),
        ),
      ];
    }
    return [
      GroupCard(
        child: Column(
          children: [
            for (var i = 0; i < list.length; i++) ...[
              if (i > 0) const RowDivider(indent: 50),
              _ReportRow(
                report: list[i],
                onConfirm: () => _vote(list[i], 1),
                onDispute: () => _vote(list[i], -1),
                onDelete: list[i].mine ? () => _delete(list[i]) : null,
              ),
            ],
          ],
        ),
      ),
      const GroupFooter('👍 heißt „Gibt’s noch“, 👎 „Stimmt nicht“. Widerlegtes verschwindet.'),
    ];
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: resolved(context, CupertinoColors.tertiarySystemFill),
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Text(text, style: AppText.subheadline),
      ),
    );
  }
}

class _ReportRow extends StatelessWidget {
  const _ReportRow({
    required this.report,
    required this.onConfirm,
    required this.onDispute,
    required this.onDelete,
  });

  final ShopReport report;
  final VoidCallback onConfirm;
  final VoidCallback onDispute;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final r = report;
    final secondary = resolved(context, AppColors.secondaryLabel);
    final accent = resolved(context, AppColors.accent);
    final sub = [
      r.kind.label,
      if (r.confirms > 0) '👍 ${r.confirms}',
      if (r.disputes > 0) '👎 ${r.disputes}',
      if (r.mine) 'von dir',
    ].join('  ·  ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
      child: Row(
        children: [
          Text(r.kind.emoji, style: const TextStyle(fontSize: 22)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        r.product,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body,
                      ),
                    ),
                    if (r.priceLabel != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        r.priceLabel!,
                        style: AppText.body.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFeatures: tabularFigures,
                        ),
                      ),
                    ],
                  ],
                ),
                Text(sub, style: AppText.footnote.copyWith(color: secondary)),
              ],
            ),
          ),
          if (onDelete != null)
            CupertinoButton(
              padding: const EdgeInsets.all(8),
              onPressed: onDelete,
              child: Icon(
                CupertinoIcons.trash,
                size: 20,
                color: secondary,
                semanticLabel: 'Löschen',
              ),
            )
          else ...[
            CupertinoButton(
              padding: const EdgeInsets.all(8),
              onPressed: onConfirm,
              child: Icon(
                r.myVote == 1 ? CupertinoIcons.hand_thumbsup_fill : CupertinoIcons.hand_thumbsup,
                size: 21,
                color: r.myVote == 1 ? accent : secondary,
                semanticLabel: 'Gibt’s noch',
              ),
            ),
            CupertinoButton(
              padding: const EdgeInsets.all(8),
              onPressed: onDispute,
              child: Icon(
                r.myVote == -1
                    ? CupertinoIcons.hand_thumbsdown_fill
                    : CupertinoIcons.hand_thumbsdown,
                size: 21,
                color: r.myVote == -1 ? accent : secondary,
                semanticLabel: 'Stimmt nicht',
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ReportForm {
  const _ReportForm(this.kind, this.product, this.priceCents);

  final DrinkKind kind;
  final String product;
  final int? priceCents;
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.placeName, required this.scrollController});

  final String placeName;
  final ScrollController scrollController;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  DrinkKind _kind = DrinkKind.beer;
  final _product = TextEditingController();
  final _price = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _product.dispose();
    _price.dispose();
    super.dispose();
  }

  void _save() {
    final product = _product.text.trim();
    if (product.length < 2) {
      setState(() => _error = 'Was gibt es? Zum Beispiel „Augustiner Helles“.');
      return;
    }
    final price = parsePriceCents(_price.text);
    if (_price.text.trim().isNotEmpty && price == null) {
      setState(() => _error = 'Preis bitte wie 1,49 eingeben.');
      return;
    }
    Navigator.of(context).pop(_ReportForm(_kind, product, price));
  }

  @override
  Widget build(BuildContext context) {
    final secondary = resolved(context, AppColors.secondaryLabel);
    return CupertinoPageScaffold(
      backgroundColor: resolved(context, CupertinoColors.systemGroupedBackground),
      navigationBar: SheetBar(
        title: 'Melden',
        onCancel: () => Navigator.of(context).pop(),
        actionLabel: 'Senden',
        onAction: _save,
      ),
      child: ListView(
        controller: widget.scrollController,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            'Was gibt es bei „${widget.placeName}“?',
            style: AppText.subheadline.copyWith(color: secondary),
          ),
          const GroupHeader('Art'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final k in DrinkKind.values)
                CupertinoButton(
                  sizeStyle: CupertinoButtonSize.small,
                  color: k == _kind
                      ? resolved(context, AppColors.accent)
                      : resolved(context, CupertinoColors.tertiarySystemFill),
                  borderRadius: const BorderRadius.all(Radius.circular(18)),
                  onPressed: () => setState(() => _kind = k),
                  child: Text(
                    '${k.emoji} ${k.label}',
                    style: TextStyle(
                      color: k == _kind
                          ? CupertinoColors.white
                          : resolved(context, AppColors.label),
                    ),
                  ),
                ),
            ],
          ),
          const GroupHeader('Produkt'),
          GroupCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: CupertinoTextField(
                controller: _product,
                placeholder: 'z. B. Augustiner Helles 0,5 l',
                decoration: null,
                maxLength: 60,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in kProductSuggestions[_kind] ?? const <String>[])
                CupertinoButton(
                  sizeStyle: CupertinoButtonSize.small,
                  color: resolved(context, CupertinoColors.tertiarySystemFill),
                  borderRadius: const BorderRadius.all(Radius.circular(14)),
                  onPressed: () => setState(() => _product.text = s),
                  child: Text(
                    s,
                    style: TextStyle(color: resolved(context, AppColors.label), fontSize: 14),
                  ),
                ),
            ],
          ),
          const GroupHeader('Preis (optional)'),
          GroupCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: CupertinoTextField(
                controller: _price,
                placeholder: '1,49',
                decoration: null,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                suffix: Text('€', style: TextStyle(color: secondary)),
              ),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                _error!,
                style: AppText.footnote.copyWith(
                  color: resolved(context, CupertinoColors.systemRed),
                ),
              ),
            ),
          const GroupFooter('Meldungen sind für alle sichtbar, aber anonym.'),
        ],
      ),
    );
  }
}
