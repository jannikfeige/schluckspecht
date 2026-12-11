import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../theme.dart';
import '../../ui/common.dart';
import '../calc.dart';
import '../drinks.dart';
import '../tracker_controller.dart';
import '../tracker_model.dart';
import 'chart.dart';
import 'ring.dart';
import 'sheets.dart';

const _weekdays = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'];
const _months = [
  'Januar',
  'Februar',
  'März',
  'April',
  'Mai',
  'Juni',
  'Juli',
  'August',
  'September',
  'Oktober',
  'November',
  'Dezember',
];

String dayText(int t) {
  final d = DateTime.fromMillisecondsSinceEpoch(t);
  return '${_weekdays[d.weekday - 1]}, ${d.day}. ${_months[d.month - 1]}';
}

/// „23:38 Uhr“, „morgen 01:10 Uhr“ oder „Sa., 13. Dez., 02:00 Uhr“.
String relDayText(int t, int now) {
  final d = DateTime.fromMillisecondsSinceEpoch(t);
  final n = DateTime.fromMillisecondsSinceEpoch(now);
  // In UTC rechnen: Bei der Zeitumstellung hat ein Tag sonst 23 oder 25 Stunden.
  final diff = DateTime.utc(
    d.year,
    d.month,
    d.day,
  ).difference(DateTime.utc(n.year, n.month, n.day)).inDays;
  if (diff == 0) return clockText(t);
  if (diff == 1) return 'morgen ${clockText(t)}';
  return '${_weekdays[d.weekday - 1].substring(0, 2)}., ${d.day}. ${_months[d.month - 1].substring(0, 3)}., ${clockText(t)}';
}

/// Rückmeldung bei erreichter Schwelle: kräftige Vibration und Hinweis.
void announceAlert(BuildContext context, LimitAlert? alert) {
  if (alert == null) return;
  HapticFeedback.heavyImpact();
  showToast(context, alert.level == Level.over ? 'Limit erreicht' : 'Fast am Limit', error: true);
}

/// Reiter „Promille“: Dein Stand.
class PromillePage extends StatefulWidget {
  const PromillePage({super.key, required this.tracker});

  final TrackerController tracker;

  @override
  State<PromillePage> createState() => _PromillePageState();
}

class _PromillePageState extends State<PromillePage> {
  Timer? _tick;

  TrackerController get _t => widget.tracker;

  @override
  void initState() {
    super.initState();
    unawaited(_t.load());
    // Der Wert ändert sich mit der Zeit, auch ohne neue Getränke.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      _t.refresh();
      announceAlert(context, _t.checkAlerts());
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _editProfile({bool first = false}) async {
    final p = await showProfileSheet(context, current: _t.profile, first: first);
    if (p != null) _t.saveProfile(p);
  }

  Future<void> _addDrink() async {
    final entry = await showAddDrinkSheet(context, _t);
    if (entry == null || !mounted) return;
    final alert = _t.add(entry);
    showToast(context, 'Eingetragen');
    announceAlert(context, alert);
  }

  void _addWater() {
    _t.add(_t.draftWater());
    HapticFeedback.lightImpact();
    showToast(context, 'Wasser eingetragen');
  }

  Future<void> _endEvening() async {
    final ok = await confirmDialog(
      context,
      title: 'Abend beenden?',
      message: 'Er wandert in den Verlauf und du startest bei 0.',
      confirm: 'Beenden',
      destructive: true,
    );
    if (ok && mounted) {
      _t.endEvening();
      showToast(context, 'Abend beendet');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _t,
      builder: (context, _) {
        final c = _t.compute();
        return CupertinoPageScaffold(
          backgroundColor: resolved(context, CupertinoColors.systemGroupedBackground),
          child: CustomScrollView(
            slivers: [
              CupertinoSliverNavigationBar(
                largeTitle: const Text('Dein Stand'),
                backgroundColor: resolved(context, CupertinoColors.systemGroupedBackground),
                border: null,
                trailing: _t.profile == null
                    ? null
                    : CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: _editProfile,
                        child: const Icon(
                          CupertinoIcons.person_crop_circle,
                          size: 28,
                          semanticLabel: 'Profil',
                        ),
                      ),
              ),
              SliverSafeArea(
                top: false,
                sliver: SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                  sliver: SliverList.list(
                    children: !_t.loaded
                        ? const [
                            SizedBox(
                              height: 200,
                              child: Center(child: CupertinoActivityIndicator()),
                            ),
                          ]
                        : c == null
                        ? [_Welcome(onStart: () => _editProfile(first: true))]
                        : _content(context, c),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _content(BuildContext context, TrackerSnapshot c) {
    final level = c.level;
    final color = resolved(context, levelColor(level));
    final secondary = resolved(context, AppColors.secondaryLabel);
    final drinks = [...?_t.evening?.drinks]..sort((a, b) => b.end.compareTo(a.end));
    return [
      Text(dayText(c.now), style: AppText.footnote.copyWith(color: secondary)),
      const SizedBox(height: 16),
      Center(
        child: PromilleRing(bac: c.bac, limit: c.limit),
      ),
      const SizedBox(height: 16),
      _Forecast(c: c),
      const SizedBox(height: 16),
      SizedBox(
        width: double.infinity,
        child: CupertinoButton(
          color: color,
          borderRadius: const BorderRadius.all(Radius.circular(14)),
          onPressed: _addDrink,
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(CupertinoIcons.plus, color: CupertinoColors.black, size: 20),
              SizedBox(width: 6),
              Text(
                'Getränk eintragen',
                style: TextStyle(color: CupertinoColors.black, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
      ?_banner(context, c),
      const GroupHeader('Limit'),
      GroupCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${formatPermille(c.bac)} von ${formatPermille(c.limit)} ‰',
              style: AppText.headline.copyWith(fontFeatures: tabularFigures),
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: 8,
                child: Stack(
                  children: [
                    Container(color: resolved(context, CupertinoColors.tertiarySystemFill)),
                    FractionallySizedBox(
                      widthFactor: (c.bac / c.limit).clamp(0.0, 1.0),
                      child: Container(color: color),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(switch (level) {
              Level.over => 'Limit erreicht. Ab hier besser nur noch Wasser.',
              Level.warn => 'Noch etwa ${formatPermille((c.limit - c.bac).clamp(0, 9))} ‰ Luft.',
              Level.ok => 'Wir melden uns, bevor du es erreichst.',
            }, style: AppText.footnote.copyWith(color: secondary)),
          ],
        ),
      ),
      const GroupHeader('Wasser'),
      GroupCard(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: _WaterRow(c: c, onAdd: _addWater),
      ),
      if (drinks.isNotEmpty) ...[
        const GroupHeader('Heute getrunken'),
        GroupCard(
          child: Column(
            children: [
              for (var i = 0; i < drinks.length; i++) ...[
                if (i > 0) const RowDivider(indent: 58),
                _DrinkRow(
                  entry: drinks[i],
                  onDelete: () {
                    _t.remove(drinks[i].id);
                    showToast(context, 'Gelöscht');
                  },
                ),
              ],
            ],
          ),
        ),
      ],
      const GroupHeader('Verlauf'),
      GroupCard(
        child: Column(
          children: [
            ActionRow(
              icon: CupertinoIcons.chart_bar_alt_fill,
              iconColor: CupertinoColors.systemMint,
              title: 'Promillekurve und frühere Abende',
              subtitle: 'Höchstwert heute ${formatPermille(c.eveningPeak)} ‰',
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  title: 'Verlauf',
                  builder: (_) => HistoryPage(tracker: _t),
                ),
              ),
            ),
            if (drinks.isNotEmpty) ...[
              const RowDivider(indent: 58),
              CupertinoListTile(
                title: Text(
                  'Abend beenden',
                  style: TextStyle(color: resolved(context, CupertinoColors.systemRed)),
                ),
                onTap: _endEvening,
              ),
            ],
          ],
        ),
      ),
      const GroupFooter(
        'Schätzwert, kein Messergebnis. Ob du fahren darfst, entscheidet kein Handy.',
      ),
    ];
  }

  Widget? _banner(BuildContext context, TrackerSnapshot c) {
    final level = c.level;
    String? strong;
    String? text;
    Color color = CupertinoColors.systemBlue;
    var water = false;
    if (level == Level.over) {
      strong = 'Über deinem Limit.';
      text = 'Gönn dir jetzt ein Wasser.';
      color = CupertinoColors.systemRed;
      water = true;
    } else if (c.peak.bac >= c.limit && c.peak.t > c.now) {
      text =
          'Mit dem, was du schon getrunken hast, kommst du auf etwa '
          '${formatPermille(c.peak.bac)} ‰.';
      color = CupertinoColors.systemOrange;
    } else if (level == Level.warn) {
      strong = 'Fast an deinem Limit.';
      text = 'Lass dir mit dem nächsten Drink Zeit.';
      color = CupertinoColors.systemOrange;
    } else if (c.sinceWater >= 2) {
      text = 'Zwei Drinks seit dem letzten Wasser.';
      strong = 'Zeit für ein Glas.';
      water = true;
    }
    if (text == null) return null;
    final col = resolved(context, color);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: GroupCard(
        color: col.withValues(alpha: 0.16),
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: col, shape: BoxShape.circle),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    if (strong != null && level != Level.ok)
                      TextSpan(
                        text: '$strong ',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    TextSpan(text: text),
                    if (strong != null && level == Level.ok)
                      TextSpan(
                        text: ' $strong',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                  ],
                ),
                style: AppText.subheadline,
              ),
            ),
            if (water)
              CupertinoButton(
                sizeStyle: CupertinoButtonSize.small,
                onPressed: _addWater,
                child: const Text('Wasser'),
              ),
          ],
        ),
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final secondary = resolved(context, AppColors.secondaryLabel);
    return Padding(
      padding: const EdgeInsets.only(top: 40),
      child: Column(
        children: [
          Icon(
            CupertinoIcons.gauge,
            size: 64,
            color: resolved(context, CupertinoColors.systemMint),
          ),
          const SizedBox(height: 16),
          const Text('Promille im Blick', style: AppText.title2, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(
            'Trag ein, was du trinkst. Die App schätzt deinen Wert, warnt vor deinem Limit '
            'und sagt dir, wann du wieder bei 0,0 ‰ bist.',
            textAlign: TextAlign.center,
            style: AppText.body.copyWith(color: secondary),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: CupertinoButton.filled(
              onPressed: onStart,
              child: const Text('Profil einrichten'),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Schätzwert, kein Messgerät. Alles bleibt auf deinem Handy.',
            textAlign: TextAlign.center,
            style: AppText.footnote.copyWith(color: secondary),
          ),
        ],
      ),
    );
  }
}

class _Forecast extends StatelessWidget {
  const _Forecast({required this.c});

  final TrackerSnapshot c;

  @override
  Widget build(BuildContext context) {
    const bold = TextStyle(fontWeight: FontWeight.w700);
    final List<InlineSpan> spans;
    if (c.alcoholic.isEmpty) {
      spans = const [TextSpan(text: 'Trag dein erstes Getränk ein, dann rechnen wir mit.')];
    } else if (formatPermille(c.peak.bac) != formatPermille(c.bac) && c.peak.t > c.now) {
      spans = [
        const TextSpan(text: 'Steigt noch auf etwa '),
        TextSpan(text: '${formatPermille(c.peak.bac)} ‰', style: bold),
        TextSpan(text: ' gegen ${clockText(c.peak.t)}.'),
      ];
    } else if (c.bac > 0.005) {
      spans = [
        const TextSpan(text: 'Wieder bei 0,0 ‰ etwa '),
        TextSpan(text: relDayText(c.sober, c.now), style: bold),
        const TextSpan(text: '.'),
      ];
    } else {
      spans = const [TextSpan(text: 'Alles abgebaut. Komm gut nach Hause.')];
    }
    return Text.rich(
      TextSpan(children: spans),
      textAlign: TextAlign.center,
      style: AppText.subheadline.copyWith(color: resolved(context, AppColors.secondaryLabel)),
    );
  }
}

class _WaterRow extends StatelessWidget {
  const _WaterRow({required this.c, required this.onAdd});

  final TrackerSnapshot c;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final target = ((c.alcoholic.length + 1) ~/ 2).clamp(1, 8);
    final dots = (c.water.length > target ? c.water.length : target).clamp(1, 8);
    final cyan = resolved(context, CupertinoColors.systemCyan);
    return Row(
      children: [
        GlassIcon(waterDrink, size: 30),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  for (var i = 0; i < dots; i++)
                    Container(
                      margin: const EdgeInsets.only(right: 5),
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i < c.water.length ? cyan : cyan.withValues(alpha: 0.2),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                c.water.isEmpty
                    ? 'Nach jedem zweiten Drink ein Glas.'
                    : '${c.water.length} ${c.water.length == 1 ? 'Glas' : 'Gläser'} heute',
                style: AppText.footnote.copyWith(
                  color: resolved(context, AppColors.secondaryLabel),
                ),
              ),
            ],
          ),
        ),
        CupertinoButton(
          padding: const EdgeInsets.all(8),
          onPressed: onAdd,
          child: Icon(
            CupertinoIcons.plus_circle_fill,
            size: 30,
            color: cyan,
            semanticLabel: 'Wasser eintragen',
          ),
        ),
      ],
    );
  }
}

class _DrinkRow extends StatelessWidget {
  const _DrinkRow({required this.entry, required this.onDelete});

  final DrinkEntry entry;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final def = findDrink(entry.drinkId);
    final mins = ((entry.end - entry.start) / 60000).round();
    final abv = entry.abv.toString().replaceAll('.0', '').replaceAll('.', ',');
    final sub = entry.isWater ? entry.size : '${entry.size}, $abv %, $mins min';
    final secondary = resolved(context, AppColors.secondaryLabel);
    final time = clockText(entry.start).replaceAll(' Uhr', '');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
      child: Row(
        children: [
          GlassIcon(def, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.name, style: AppText.body),
                Text(sub, style: AppText.footnote.copyWith(color: secondary)),
              ],
            ),
          ),
          Text(
            time,
            style: AppText.subheadline.copyWith(color: secondary, fontFeatures: tabularFigures),
          ),
          CupertinoButton(
            padding: const EdgeInsets.all(8),
            onPressed: onDelete,
            child: Icon(
              CupertinoIcons.minus_circle_fill,
              size: 22,
              color: resolved(context, AppColors.tertiaryLabel),
              semanticLabel: '${entry.name} um $time löschen',
            ),
          ),
        ],
      ),
    );
  }
}

/// Promillekurve heute und frühere Abende.
class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key, required this.tracker});

  final TrackerController tracker;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: tracker,
      builder: (context, _) {
        final c = tracker.compute();
        final archive = tracker.archive.reversed.toList();
        final secondary = resolved(context, AppColors.secondaryLabel);
        return CupertinoPageScaffold(
          backgroundColor: resolved(context, CupertinoColors.systemGroupedBackground),
          navigationBar: CupertinoNavigationBar(
            middle: const Text('Verlauf'),
            previousPageTitle: 'Dein Stand',
            backgroundColor: resolved(context, CupertinoColors.systemGroupedBackground),
            border: null,
          ),
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                if (c != null)
                  GroupCard(
                    padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Text(
                            'Höchstwert heute',
                            style: AppText.footnote.copyWith(color: secondary),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 4, bottom: 8),
                          child: Text(
                            c.series.isEmpty ? '–' : '${formatPermille(c.eveningPeak)} ‰',
                            style: AppText.title2.copyWith(fontFeatures: tabularFigures),
                          ),
                        ),
                        PromilleChart(snapshot: c),
                      ],
                    ),
                  ),
                const GroupHeader('Frühere Abende'),
                if (archive.isEmpty)
                  const GroupFooter('Wenn du einen Abend beendest, landet er hier.')
                else ...[
                  GroupCard(
                    child: Column(
                      children: [
                        for (var i = 0; i < archive.length; i++) ...[
                          if (i > 0) const RowDivider(),
                          CupertinoListTile(
                            title: Text(dayText(archive[i].startedAt)),
                            subtitle: Text(
                              '${archive[i].drinks} ${archive[i].drinks == 1 ? 'Getränk' : 'Getränke'}, '
                              '${archive[i].water} Wasser',
                            ),
                            additionalInfo: Text('${formatPermille(archive[i].peak)} ‰'),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const GroupFooter('Gespeichert wird nur auf diesem Gerät.'),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
