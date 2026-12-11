import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../theme.dart';
import '../../ui/common.dart';
import '../calc.dart';
import '../drinks.dart';
import '../tracker_controller.dart';
import '../tracker_model.dart';

String clockText(int t) {
  final d = DateTime.fromMillisecondsSinceEpoch(t);
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')} Uhr';
}

double? parseNum(String text) => double.tryParse(text.replaceAll(',', '.').trim());

/// Sheet-Kopf wie in iOS: links Abbrechen, Mitte Titel, rechts Aktion.
class SheetBar extends StatelessWidget implements ObstructingPreferredSizeWidget {
  const SheetBar({
    super.key,
    required this.title,
    this.onCancel,
    required this.actionLabel,
    required this.onAction,
  });

  final String title;
  final VoidCallback? onCancel;
  final String actionLabel;
  final VoidCallback? onAction;

  @override
  Size get preferredSize => const Size.fromHeight(44);

  @override
  bool shouldFullyObstruct(BuildContext context) => true;

  @override
  Widget build(BuildContext context) {
    return CupertinoNavigationBar(
      automaticallyImplyLeading: false,
      backgroundColor: resolved(context, CupertinoColors.systemGroupedBackground),
      border: null,
      leading: onCancel == null
          ? null
          : CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: onCancel,
              child: const Text('Abbrechen'),
            ),
      middle: Text(title),
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: onAction,
        child: Text(actionLabel, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
    );
  }
}

/// „Was trinkst du?“ – gibt den neuen Eintrag zurück oder `null`.
Future<DrinkEntry?> showAddDrinkSheet(BuildContext context, TrackerController tracker) {
  return showCupertinoSheet<DrinkEntry>(
    context: context,
    scrollableBuilder: (context, controller) =>
        _AddDrinkSheet(tracker: tracker, scrollController: controller),
  );
}

class _AddDrinkSheet extends StatefulWidget {
  const _AddDrinkSheet({required this.tracker, required this.scrollController});

  final TrackerController tracker;
  final ScrollController scrollController;

  @override
  State<_AddDrinkSheet> createState() => _AddDrinkSheetState();
}

class _AddDrinkSheetState extends State<_AddDrinkSheet> {
  String _drinkId = 'beer';
  bool _alreadyDone = true;
  int _duration = 30;
  bool _custom = false;
  final _ml = TextEditingController();
  final _abv = TextEditingController();

  DrinkDef get _def => findDrink(_drinkId);

  @override
  void initState() {
    super.initState();
    _fillCustom();
  }

  @override
  void dispose() {
    _ml.dispose();
    _abv.dispose();
    super.dispose();
  }

  void _fillCustom() {
    _ml.text = _plain(_def.ml);
    _abv.text = _plain(_def.abv);
  }

  static String _plain(double v) =>
      (v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v').replaceAll('.', ',');

  DrinkEntry _draft() {
    final ml = _custom ? (parseNum(_ml.text) ?? _def.ml).clamp(10.0, 2000.0) : null;
    final abv = _custom ? (parseNum(_abv.text) ?? _def.abv).clamp(0.0, 80.0) : null;
    return widget.tracker.draft(
      _def,
      alreadyDone: _alreadyDone,
      durationMin: _duration,
      ml: ml,
      abv: abv,
    );
  }

  String _preview() {
    final e = _draft();
    if (e.isWater) return 'Wasser zählt für deinen Wasser-Tracker.';
    final grams = alcoholGrams(e.ml, e.abv).round();
    final peak = widget.tracker.previewPeak(e);
    if (peak == null) return 'Etwa $grams g Alkohol.';
    return 'Etwa $grams g Alkohol. Damit kommst du gegen ${clockText(peak.t)} '
        'auf rund ${formatPermille(peak.bac)} ‰.';
  }

  @override
  Widget build(BuildContext context) {
    final water = _def.abv == 0;
    final accent = resolved(context, CupertinoColors.systemMint);
    final secondary = resolved(context, AppColors.secondaryLabel);
    return CupertinoPageScaffold(
      backgroundColor: resolved(context, CupertinoColors.systemGroupedBackground),
      navigationBar: SheetBar(
        title: 'Was trinkst du?',
        onCancel: () => Navigator.of(context).pop(),
        actionLabel: 'Hinzufügen',
        onAction: () {
          HapticFeedback.lightImpact();
          Navigator.of(context).pop(_draft());
        },
      ),
      child: ListView(
        controller: widget.scrollController,
        padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.paddingOf(context).bottom + 24),
        children: [
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.82,
            children: [
              for (final d in kDrinks)
                _DrinkOption(
                  drink: d,
                  selected: d.id == _drinkId,
                  accent: accent,
                  onTap: () => setState(() {
                    _drinkId = d.id;
                    _custom = false;
                    _fillCustom();
                  }),
                ),
            ],
          ),
          if (!water) ...[
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<bool>(
                groupValue: _alreadyDone,
                onValueChanged: (v) => setState(() => _alreadyDone = v ?? true),
                children: const {true: Text('Schon getrunken'), false: Text('Fange jetzt an')},
              ),
            ),
            const SizedBox(height: 18),
            Text(
              _alreadyDone ? 'Wie lange hat es gedauert?' : 'Wie lange wirst du ungefähr brauchen?',
              style: AppText.footnote.copyWith(color: secondary),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in kDurations)
                  _Chip(
                    label: '$m min',
                    selected: m == _duration,
                    accent: accent,
                    onTap: () => setState(() => _duration = m),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          CupertinoButton(
            padding: EdgeInsets.zero,
            alignment: Alignment.centerLeft,
            onPressed: () => setState(() => _custom = !_custom),
            child: Text(
              _custom ? 'Katalogmenge verwenden' : 'Eigene Menge und Stärke',
              style: TextStyle(color: accent),
            ),
          ),
          if (_custom)
            GroupCard(
              child: Column(
                children: [
                  _NumberRow(
                    label: 'Menge',
                    unit: 'ml',
                    controller: _ml,
                    onChanged: () => setState(() {}),
                  ),
                  const RowDivider(),
                  _NumberRow(
                    label: 'Alkohol',
                    unit: '%',
                    controller: _abv,
                    onChanged: () => setState(() {}),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 14),
          Text(_preview(), style: AppText.footnote.copyWith(color: secondary)),
        ],
      ),
    );
  }
}

class _DrinkOption extends StatelessWidget {
  const _DrinkOption({
    required this.drink,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final DrinkDef drink;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${drink.name} ${drink.size}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: ShapeDecoration(
            color: selected
                ? accent.withValues(alpha: 0.16)
                : resolved(context, CupertinoColors.secondarySystemGroupedBackground),
            shape: RoundedSuperellipseBorder(
              borderRadius: const BorderRadius.all(Radius.circular(12)),
              side: BorderSide(color: selected ? accent : const Color(0x00000000), width: 2),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              GlassIcon(drink, size: 34),
              const SizedBox(height: 4),
              Text(
                drink.name,
                maxLines: 1,
                style: AppText.footnote.copyWith(fontWeight: FontWeight.w600),
              ),
              Text(
                drink.size,
                maxLines: 1,
                style: AppText.caption.copyWith(color: resolved(context, AppColors.secondaryLabel)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: CupertinoButton(
        sizeStyle: CupertinoButtonSize.small,
        color: selected ? accent : resolved(context, CupertinoColors.tertiarySystemFill),
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        onPressed: onTap,
        child: Text(
          label,
          style: TextStyle(
            color: selected ? CupertinoColors.black : resolved(context, AppColors.label),
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

class _NumberRow extends StatelessWidget {
  const _NumberRow({
    required this.label,
    required this.unit,
    required this.controller,
    required this.onChanged,
  });

  final String label;
  final String unit;
  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: AppText.body)),
          SizedBox(
            width: 110,
            child: CupertinoTextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.right,
              decoration: null,
              suffix: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(
                  unit,
                  style: TextStyle(color: resolved(context, AppColors.secondaryLabel)),
                ),
              ),
              onChanged: (_) => onChanged(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Profil: Körperdaten, Limit, Heimweg. Gibt das neue Profil zurück oder `null`.
/// Beim ersten Mal ([first]) gibt es kein „Abbrechen“.
Future<TrackerProfile?> showProfileSheet(
  BuildContext context, {
  TrackerProfile? current,
  bool first = false,
}) {
  return showCupertinoSheet<TrackerProfile>(
    context: context,
    enableDrag: !first,
    scrollableBuilder: (context, controller) =>
        _ProfileSheet(current: current, first: first, scrollController: controller),
  );
}

class _ProfileSheet extends StatefulWidget {
  const _ProfileSheet({required this.current, required this.first, required this.scrollController});

  final TrackerProfile? current;
  final bool first;
  final ScrollController scrollController;

  @override
  State<_ProfileSheet> createState() => _ProfileSheetState();
}

class _ProfileSheetState extends State<_ProfileSheet> {
  late Sex _sex = widget.current?.sex ?? Sex.male;
  late double _limit = widget.current?.limit ?? 0.5;
  late final _weight = TextEditingController(text: _fmt(widget.current?.weight));
  late final _height = TextEditingController(text: _fmt(widget.current?.height));
  late final _age = TextEditingController(text: _fmt(widget.current?.age));
  late final _home = TextEditingController(text: widget.current?.homeAddress ?? '');
  late final _contactName = TextEditingController(text: widget.current?.contactName ?? '');
  late final _contactPhone = TextEditingController(text: widget.current?.contactPhone ?? '');
  String? _error;

  static String _fmt(double? v) =>
      v == null ? '' : (v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v').replaceAll('.', ',');

  @override
  void dispose() {
    for (final c in [_weight, _height, _age, _home, _contactName, _contactPhone]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _range(TextEditingController c, double lo, double hi) {
    final n = parseNum(c.text);
    return n != null && n >= lo && n <= hi ? n : null;
  }

  void _save() {
    final weight = _range(_weight, 35, 250);
    if (weight == null) {
      setState(() => _error = 'Bitte dein Gewicht eintragen (35–250 kg).');
      HapticFeedback.heavyImpact();
      return;
    }
    Navigator.of(context).pop(
      TrackerProfile(
        sex: _sex,
        weight: weight,
        height: _range(_height, 120, 230),
        age: _range(_age, 16, 110),
        limit: (_limit * 10).round() / 10,
        homeAddress: _home.text.trim(),
        contactName: _contactName.text.trim(),
        contactPhone: _contactPhone.text.trim(),
      ),
    );
  }

  Widget _field(String label, TextEditingController c, {String? placeholder, TextInputType? type}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          SizedBox(width: 110, child: Text(label, style: AppText.body)),
          Expanded(
            child: CupertinoTextField(
              controller: c,
              placeholder: placeholder,
              keyboardType: type,
              decoration: null,
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final number = const TextInputType.numberWithOptions(decimal: true);
    final secondary = resolved(context, AppColors.secondaryLabel);
    return CupertinoPageScaffold(
      backgroundColor: resolved(context, CupertinoColors.systemGroupedBackground),
      navigationBar: SheetBar(
        title: widget.first ? 'Willkommen' : 'Profil',
        onCancel: widget.first ? null : () => Navigator.of(context).pop(),
        actionLabel: widget.first ? 'Los geht’s' : 'Fertig',
        onAction: _save,
      ),
      child: ListView(
        controller: widget.scrollController,
        padding: EdgeInsets.fromLTRB(16, 8, 16, MediaQuery.paddingOf(context).bottom + 24),
        children: [
          if (widget.first)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
              child: Text(
                'Für die Schätzung brauchen wir ein paar Angaben. Alles bleibt auf deinem Handy.',
                style: AppText.subheadline.copyWith(color: secondary),
              ),
            ),
          const GroupHeader('Körper'),
          GroupCard(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: SizedBox(
                    width: double.infinity,
                    child: CupertinoSlidingSegmentedControl<Sex>(
                      groupValue: _sex,
                      onValueChanged: (v) => setState(() => _sex = v ?? Sex.male),
                      children: const {Sex.male: Text('Mann'), Sex.female: Text('Frau')},
                    ),
                  ),
                ),
                const RowDivider(),
                _field('Gewicht', _weight, placeholder: 'kg', type: number),
                const RowDivider(),
                _field('Größe', _height, placeholder: 'cm (optional)', type: number),
                const RowDivider(),
                _field('Alter', _age, placeholder: 'Jahre (optional)', type: number),
              ],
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
          const GroupFooter('Mit Größe und Alter wird die Schätzung genauer.'),
          const GroupHeader('Dein Limit'),
          GroupCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${formatPermille(_limit)} ‰',
                      style: AppText.headline.copyWith(fontFeatures: tabularFigures),
                    ),
                  ),
                  CupertinoButton(
                    padding: const EdgeInsets.all(8),
                    onPressed: _limit <= 0.1
                        ? null
                        : () => setState(() => _limit = ((_limit - 0.1) * 10).round() / 10),
                    child: const Icon(CupertinoIcons.minus_circle_fill, size: 30),
                  ),
                  CupertinoButton(
                    padding: const EdgeInsets.all(8),
                    onPressed: _limit >= 2
                        ? null
                        : () => setState(() => _limit = ((_limit + 0.1) * 10).round() / 10),
                    child: const Icon(CupertinoIcons.plus_circle_fill, size: 30),
                  ),
                ],
              ),
            ),
          ),
          const GroupFooter('Ab 70 % und beim Erreichen meldet sich die App.'),
          const GroupHeader('Heimweg'),
          GroupCard(
            child: Column(
              children: [
                _field(
                  'Adresse',
                  _home,
                  placeholder: 'Straße, Ort',
                  type: TextInputType.streetAddress,
                ),
                const RowDivider(),
                _field('Vertrauensperson', _contactName, placeholder: 'Name'),
                const RowDivider(),
                _field('Telefon', _contactPhone, placeholder: '+49 …', type: TextInputType.phone),
              ],
            ),
          ),
          const GroupFooter(
            'Die App liefert einen Schätzwert, kein Messergebnis. Fahranfänger und alle unter 21 '
            'dürfen in Deutschland gar nicht trinken und fahren.',
          ),
        ],
      ),
    );
  }
}
