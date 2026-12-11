import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../backend/backend.dart';

import '../theme.dart';
import '../tracker/calc.dart';
import '../tracker/tracker_controller.dart';
import '../ui/common.dart';
import 'party_api.dart';
import 'party_controller.dart';
import '../ui/glass.dart';

Color hexColor(String hex) {
  final v = int.tryParse(hex.replaceFirst('#', ''), radix: 16) ?? 0x63E6E2;
  return Color(0xFF000000 | v);
}

String agoText(DateTime t, DateTime now) {
  final min = now.difference(t).inMinutes;
  if (min < 1) return 'gerade eben';
  if (min < 60) return 'vor $min min';
  return 'vor ${(min / 60).round()} h';
}

const _weekdays = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'];

/// Reiter „Party“: gemeinsam tracken.
class PartyPage extends StatefulWidget {
  const PartyPage({super.key, required this.party, this.picker});

  final PartyController party;

  /// Für Tests austauschbar.
  final ImagePicker? picker;

  @override
  State<PartyPage> createState() => _PartyPageState();
}

class _PartyPageState extends State<PartyPage> {
  final _text = TextEditingController();
  Uint8List? _photo;

  PartyController get _p => widget.party;

  @override
  void initState() {
    super.initState();
    unawaited(_p.start());
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _openSheet({required bool start}) async {
    if (!_p.configured) {
      showToast(context, 'Party-Server fehlt noch', error: true);
      return;
    }
    if (!_p.local.consent && !await _askConsent()) return;
    if (!mounted) return;
    final result = await showCupertinoSheet<_PartyForm>(
      context: context,
      scrollableBuilder: (context, controller) => GlassSheetSurface(
        child: _PartySheet(start: start, local: _p.local, scrollController: controller),
      ),
    );
    if (result == null || !mounted) return;
    try {
      await _p.startOrJoin(
        code: start ? null : result.code,
        name: result.name,
        displayName: result.displayName,
        color: result.color,
      );
      if (mounted) showToast(context, start ? 'Party gestartet' : 'Beigetreten');
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  /// Einmal vor dem ersten Start oder Beitritt: Was geteilt und gespeichert wird.
  Future<bool> _askConsent() async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('Bevor du mitmachst'),
        content: const Text(
          '\nDein Spitzname, dein geschätzter Promillewert, dein Limit und deine Posts und '
          'Fotos werden mit der Gruppe geteilt und dafür auf dem Schluckspecht-Server '
          '(Supabase, Frankfurt) gespeichert.\n\n'
          'Was du trinkst, dein Gewicht und dein Standort bleiben auf dem Handy. '
          'Partys werden 7 Tage nach dem Ende gelöscht, alles andere jederzeit hier '
          'unter „Meine Daten löschen“.',
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => unawaited(_openPrivacy()),
            child: const Text('Datenschutz lesen'),
          ),
          CupertinoDialogAction(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Abbrechen'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Zustimmen'),
          ),
        ],
      ),
    );
    if (ok != true) return false;
    await _p.acceptConsent();
    return true;
  }

  Future<void> _openPrivacy() async {
    try {
      await launchUrl(Uri.parse(privacyUrl), mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) showToast(context, 'Link ließ sich nicht öffnen', error: true);
    }
  }

  Future<void> _deleteData() async {
    final ok = await confirmDialog(
      context,
      title: 'Alles auf dem Server löschen?',
      message:
          'Gelöscht werden deine Party-Mitgliedschaften, Posts, Fotos, Reaktionen und '
          'Sortiments-Meldungen. Partys, die du gestartet hast, enden für alle. '
          'Dein Tracker auf dem Handy bleibt.',
      confirm: 'Löschen',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await _p.deleteMyData();
      if (mounted) showToast(context, 'Deine Daten sind gelöscht');
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  Future<void> _invite() async {
    final party = _p.data?.party;
    if (party == null) return;
    await SharePlus.instance.share(
      ShareParams(
        text: 'Komm zur Party „${party.name}“ in Schluckspecht. Code: ${party.code}',
        subject: party.name,
      ),
    );
  }

  Future<void> _leave() async {
    final ok = await confirmDialog(
      context,
      title: 'Party verlassen?',
      message: 'Die anderen sehen deinen Stand dann nicht mehr.',
      confirm: 'Verlassen',
      destructive: true,
    );
    if (!ok) return;
    await _p.leave();
    if (mounted) showToast(context, 'Party verlassen');
  }

  Future<void> _pickPhoto() async {
    final source = await showCupertinoModalPopup<ImageSource>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.of(context).pop(ImageSource.camera),
            child: const Text('Foto aufnehmen'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.of(context).pop(ImageSource.gallery),
            child: const Text('Aus Fotos wählen'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
      ),
    );
    if (source == null) return;
    try {
      final file = await (widget.picker ?? ImagePicker()).pickImage(
        source: source,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 82,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (mounted) setState(() => _photo = bytes);
    } catch (_) {
      if (mounted) showToast(context, 'Kein Zugriff auf Fotos', error: true);
    }
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty && _photo == null) return;
    try {
      await _p.post(text, _photo);
      _text.clear();
      setState(() => _photo = null);
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _p,
      builder: (context, _) {
        final data = _p.data;
        final inParty = _p.inParty && data != null;
        final bg = resolved(context, AppColors.background);
        return CupertinoPageScaffold(
          backgroundColor: bg,
          child: CustomScrollView(
            slivers: [
              CupertinoSliverNavigationBar(
                largeTitle: Text(inParty ? data.party.name : 'Party'),
                // Durchscheinend: Inhalt läuft unscharf darunter (Scroll-Kanten-Effekt).
                backgroundColor: resolved(context, AppColors.background).withValues(alpha: 0.72),
                border: null,
                trailing: inParty
                    ? GlassButton(
                        label: 'Einladen',
                        icon: CupertinoIcons.person_add,
                        semanticLabel: 'Freunde einladen',
                        onPressed: _invite,
                      )
                    : null,
              ),
              SliverSafeArea(
                top: false,
                sliver: SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                  sliver: SliverList.list(
                    children: inParty
                        ? _live(context, data)
                        : _p.inParty && _p.status == PartyStatus.error
                        ? [_ErrorState(text: _p.error, onRetry: _p.connect)]
                        : _p.inParty
                        ? const [
                            SizedBox(
                              height: 200,
                              child: Center(child: CupertinoActivityIndicator()),
                            ),
                          ]
                        : [
                            _EmptyState(
                              configured: _p.configured,
                              note: _p.error,
                              onStart: () => _openSheet(start: true),
                              onJoin: () => _openSheet(start: false),
                            ),
                            if (_p.configured)
                              _PrivacyCard(
                                busy: _p.busy,
                                onPrivacy: _openPrivacy,
                                onDelete: _deleteData,
                              ),
                          ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _live(BuildContext context, PartyState data) {
    final uid = data.uid;
    final now = DateTime.now();
    final members = [...data.members]
      ..sort((a, b) {
        if (a.userId == uid) return -1;
        if (b.userId == uid) return 1;
        return a.joinedAt.compareTo(b.joinedAt);
      });
    final byId = {for (final m in data.members) m.userId: m};
    final secondary = resolved(context, AppColors.secondaryLabel);
    return [
      Text('Code ${data.party.code}', style: AppText.footnote.copyWith(color: secondary)),
      const SizedBox(height: 12),
      Wrap(
        spacing: -8,
        children: [for (final m in members) _Avatar(member: m, uid: uid, size: 40)],
      ),
      const GroupHeader('Alle ungefähr, live'),
      GroupCard(
        child: Column(
          children: [
            for (var i = 0; i < members.length; i++) ...[
              if (i > 0) const RowDivider(indent: 60),
              _MemberRow(member: members[i], uid: uid, now: now),
            ],
          ],
        ),
      ),
      const GroupHeader('Feed'),
      GroupCard(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
        child: Column(
          children: [
            if (_photo != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                child: Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(_photo!, height: 160, fit: BoxFit.cover),
                    ),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => setState(() => _photo = null),
                        child: const Icon(
                          CupertinoIcons.xmark_circle_fill,
                          color: CupertinoColors.white,
                          semanticLabel: 'Foto entfernen',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Row(
              children: [
                CupertinoButton(
                  padding: const EdgeInsets.all(8),
                  onPressed: _p.busy ? null : _pickPhoto,
                  child: const Icon(CupertinoIcons.camera_fill, semanticLabel: 'Foto'),
                ),
                Expanded(
                  child: CupertinoTextField(
                    controller: _text,
                    placeholder: 'Was ist los?',
                    maxLength: 280,
                    decoration: null,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                CupertinoButton(
                  padding: const EdgeInsets.all(8),
                  onPressed: _p.busy || (_text.text.trim().isEmpty && _photo == null)
                      ? null
                      : _send,
                  child: _p.busy
                      ? const CupertinoActivityIndicator()
                      : const Icon(
                          CupertinoIcons.arrow_up_circle_fill,
                          size: 30,
                          semanticLabel: 'Senden',
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
      if (data.posts.isEmpty)
        const GroupFooter('Noch nichts gepostet. Wie wär’s mit einem Foto der ersten Runde?')
      else
        for (final post in data.posts)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _PostCard(
              post: post,
              author: byId[post.userId],
              uid: uid,
              now: now,
              onReact: (emoji, on) async {
                HapticFeedback.selectionClick();
                try {
                  await _p.react(post.id, emoji, on);
                } catch (e) {
                  if (context.mounted) showToast(context, '$e', error: true);
                }
              },
              onDelete: () async {
                if (!await confirmDialog(
                  context,
                  title: 'Post löschen?',
                  confirm: 'Löschen',
                  destructive: true,
                )) {
                  return;
                }
                try {
                  await _p.deletePost(post.id);
                } catch (e) {
                  if (context.mounted) showToast(context, '$e', error: true);
                }
              },
            ),
          ),
      const SizedBox(height: 24),
      GroupCard(
        child: CupertinoListTile(
          title: Text(
            'Party verlassen',
            style: TextStyle(color: resolved(context, AppColors.danger)),
          ),
          onTap: _leave,
        ),
      ),
      const GroupFooter(
        'Geteilt wird nur dein geschätzter Wert und dein Limit, nicht was du trinkst.',
      ),
      _PrivacyCard(busy: _p.busy, onPrivacy: _openPrivacy, onDelete: _deleteData),
    ];
  }
}

/// Datenschutz-Link und „Meine Daten löschen“, unten auf der Party-Seite.
class _PrivacyCard extends StatelessWidget {
  const _PrivacyCard({required this.busy, required this.onPrivacy, required this.onDelete});

  final bool busy;
  final Future<void> Function() onPrivacy;
  final Future<void> Function() onDelete;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const GroupHeader('Deine Daten'),
        GroupCard(
          child: Column(
            children: [
              ActionRow(
                icon: CupertinoIcons.lock_shield_fill,
                iconColor: AppColors.good,
                title: 'Datenschutz',
                onTap: onPrivacy,
              ),
              const RowDivider(indent: 58),
              ActionRow(
                icon: CupertinoIcons.trash_fill,
                iconColor: AppColors.danger,
                title: 'Meine Daten löschen',
                subtitle: 'Alles von diesem Handy auf dem Server',
                onTap: busy ? null : onDelete,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.configured,
    required this.note,
    required this.onStart,
    required this.onJoin,
  });

  final bool configured;
  final String? note;
  final VoidCallback onStart;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final secondary = resolved(context, AppColors.secondaryLabel);
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Column(
        children: [
          Icon(CupertinoIcons.person_2_fill, size: 64, color: resolved(context, AppColors.accent)),
          const SizedBox(height: 16),
          const Text('Gemeinsam unterwegs', style: AppText.title2),
          const SizedBox(height: 8),
          Text(
            'Starte eine Party oder tritt mit einem Code bei. Ihr seht live, wo alle ungefähr '
            'stehen, und teilt Fotos des Abends.',
            textAlign: TextAlign.center,
            style: AppText.body.copyWith(color: secondary),
          ),
          if (note != null) ...[
            const SizedBox(height: 12),
            Text(note!, style: AppText.footnote.copyWith(color: secondary)),
          ],
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: CupertinoButton.filled(
              borderRadius: const BorderRadius.all(Radius.circular(100)),
              onPressed: configured ? onStart : null,
              child: const Text('Party starten'),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: CupertinoButton(
              color: AppColors.resolve(AppColors.fill, context),
              foregroundColor: AppColors.resolve(AppColors.label, context),
              borderRadius: const BorderRadius.all(Radius.circular(100)),
              onPressed: configured ? onJoin : null,
              child: const Text('Mit Code beitreten'),
            ),
          ),
          if (!configured) ...[
            const SizedBox(height: 12),
            Text(
              'Der Party-Server ist noch nicht eingerichtet.',
              textAlign: TextAlign.center,
              style: AppText.footnote.copyWith(color: secondary),
            ),
          ],
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.text, required this.onRetry});

  final String? text;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 40),
      child: Column(
        children: [
          Text(
            text ?? 'Keine Verbindung zum Party-Server.',
            textAlign: TextAlign.center,
            style: AppText.body.copyWith(color: resolved(context, AppColors.secondaryLabel)),
          ),
          const SizedBox(height: 16),
          CupertinoButton(
            color: AppColors.resolve(AppColors.fill, context),
            foregroundColor: AppColors.resolve(AppColors.label, context),
            borderRadius: const BorderRadius.all(Radius.circular(100)),
            onPressed: onRetry,
            child: const Text('Erneut versuchen'),
          ),
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.member, required this.uid, this.size = 32});

  final PartyMember? member;
  final String uid;
  final double size;

  @override
  Widget build(BuildContext context) {
    final m = member;
    final me = m?.userId == uid;
    final name = m?.displayName.trim() ?? '';
    final initial = me ? 'Du' : (name.isEmpty ? '?' : name.characters.first.toUpperCase());
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: m == null ? CupertinoColors.systemGrey : hexColor(m.color),
        shape: BoxShape.circle,
        border: Border.all(color: resolved(context, AppColors.background), width: 2),
      ),
      child: Text(
        initial,
        style: TextStyle(
          color: CupertinoColors.black,
          fontWeight: FontWeight.w700,
          fontSize: size * (me ? 0.34 : 0.42),
        ),
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.member, required this.uid, required this.now});

  final PartyMember member;
  final String uid;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final stale = now.difference(member.updatedAt) > const Duration(minutes: 15);
    final level = levelOf(member.bac, member.limit);
    final secondary = resolved(context, AppColors.secondaryLabel);
    final name = member.userId == uid ? 'Du' : member.displayName;
    return Semantics(
      label: '$name, etwa ${formatPermille(member.bac)} Promille',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(
          children: [
            _Avatar(member: member, uid: uid),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.body,
                        ),
                      ),
                      if (stale) ...[
                        const SizedBox(width: 6),
                        Text(
                          agoText(member.updatedAt, now),
                          style: AppText.caption.copyWith(color: secondary),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: SizedBox(
                      height: 5,
                      child: Stack(
                        children: [
                          Container(color: resolved(context, AppColors.fill)),
                          FractionallySizedBox(
                            widthFactor: member.limit <= 0
                                ? 0
                                : (member.bac / member.limit).clamp(0.0, 1.0),
                            child: Container(color: resolved(context, levelColor(level))),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Text(
              '${formatPermille(member.bac)} ‰',
              style: AppText.headline.copyWith(fontFeatures: tabularFigures),
            ),
          ],
        ),
      ),
    );
  }
}

class _PostCard extends StatelessWidget {
  const _PostCard({
    required this.post,
    required this.author,
    required this.uid,
    required this.now,
    required this.onReact,
    required this.onDelete,
  });

  final PartyPost post;
  final PartyMember? author;
  final String uid;
  final DateTime now;
  final void Function(String emoji, bool on) onReact;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final secondary = resolved(context, AppColors.secondaryLabel);
    final mine = post.userId == uid;
    final name = mine ? 'Du' : author?.displayName ?? 'Ehemaliger Gast';
    return GroupCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
            child: Row(
              children: [
                _Avatar(member: author, uid: uid, size: 26),
                const SizedBox(width: 8),
                Text(name, style: AppText.subheadline.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(width: 6),
                Text(
                  agoText(post.createdAt, now),
                  style: AppText.footnote.copyWith(color: secondary),
                ),
                const Spacer(),
                if (mine)
                  CupertinoButton(
                    sizeStyle: CupertinoButtonSize.small,
                    onPressed: onDelete,
                    child: const Text('Löschen'),
                  ),
              ],
            ),
          ),
          if (post.imageUrl != null)
            Image.network(
              post.imageUrl!,
              width: double.infinity,
              fit: BoxFit.cover,
              semanticLabel: 'Foto von $name',
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          if ((post.body ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Text(post.body!, style: AppText.body),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
            child: Wrap(
              spacing: 6,
              children: [
                for (final emoji in kPartyEmojis)
                  () {
                    final count = post.reactions.where((r) => r.emoji == emoji).length;
                    final pressed = post.reactions.any((r) => r.emoji == emoji && r.userId == uid);
                    return Semantics(
                      button: true,
                      selected: pressed,
                      label: '$emoji $count',
                      excludeSemantics: true,
                      child: CupertinoButton(
                        sizeStyle: CupertinoButtonSize.small,
                        color: pressed
                            ? resolved(context, AppColors.accent).withValues(alpha: 0.22)
                            : resolved(context, AppColors.fill),
                        borderRadius: const BorderRadius.all(Radius.circular(16)),
                        onPressed: () => onReact(emoji, !pressed),
                        child: Text(
                          count == 0 ? emoji : '$emoji $count',
                          style: AppText.subheadline,
                        ),
                      ),
                    );
                  }(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PartyForm {
  const _PartyForm({
    required this.name,
    required this.code,
    required this.displayName,
    required this.color,
  });

  final String name;
  final String code;
  final String displayName;
  final String color;
}

class _PartySheet extends StatefulWidget {
  const _PartySheet({required this.start, required this.local, required this.scrollController});

  final bool start;
  final PartyLocal local;
  final ScrollController scrollController;

  @override
  State<_PartySheet> createState() => _PartySheetState();
}

class _PartySheetState extends State<_PartySheet> {
  final _name = TextEditingController();
  final _code = TextEditingController();
  late final _displayName = TextEditingController(text: widget.local.displayName);
  late String _color = widget.local.color;
  String? _error;
  final String _placeholder = '${_weekdays[DateTime.now().weekday - 1]}abend';

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _displayName.dispose();
    super.dispose();
  }

  void _confirm() {
    final displayName = _displayName.text.trim();
    final code = _code.text.trim().toUpperCase();
    if (displayName.isEmpty) {
      setState(() => _error = 'Wie sollen dich die anderen sehen? Name fehlt.');
      return;
    }
    if (!widget.start && !RegExp(r'^[A-Z0-9]{6}$').hasMatch(code)) {
      setState(() => _error = 'Der Code hat 6 Zeichen.');
      return;
    }
    Navigator.of(context).pop(
      _PartyForm(
        name: _name.text.trim().isEmpty ? _placeholder : _name.text.trim(),
        code: code,
        displayName: displayName.length > 24 ? displayName.substring(0, 24) : displayName,
        color: _color,
      ),
    );
  }

  Widget _row(String label, Widget field) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: Row(
      children: [
        SizedBox(width: 100, child: Text(label, style: AppText.body)),
        Expanded(child: field),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: const Color(0x00000000),
      navigationBar: GlassSheetBar(
        title: widget.start ? 'Party starten' : 'Party beitreten',
        onCancel: () => Navigator.of(context).pop(),
        actionLabel: widget.start ? 'Starten' : 'Beitreten',
        onAction: _confirm,
      ),
      child: ListView(
        controller: widget.scrollController,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          GroupCard(
            child: Column(
              children: [
                if (widget.start)
                  _row(
                    'Name',
                    CupertinoTextField(
                      controller: _name,
                      placeholder: _placeholder,
                      decoration: null,
                      maxLength: 40,
                    ),
                  )
                else
                  _row(
                    'Code',
                    CupertinoTextField(
                      controller: _code,
                      placeholder: 'K7Q2MX',
                      decoration: null,
                      autofocus: true,
                      textCapitalization: TextCapitalization.characters,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                        LengthLimitingTextInputFormatter(6),
                        TextInputFormatter.withFunction(
                          (_, v) => v.copyWith(text: v.text.toUpperCase()),
                        ),
                      ],
                    ),
                  ),
                const RowDivider(),
                _row(
                  'Dein Name',
                  CupertinoTextField(
                    controller: _displayName,
                    placeholder: 'z. B. Jannik',
                    decoration: null,
                    maxLength: 24,
                  ),
                ),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                _error!,
                style: AppText.footnote.copyWith(color: resolved(context, AppColors.danger)),
              ),
            ),
          const GroupHeader('Deine Farbe'),
          GroupCard(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final c in kPartyColors)
                  Semantics(
                    button: true,
                    selected: c == _color,
                    label: 'Farbe $c',
                    excludeSemantics: true,
                    child: GestureDetector(
                      onTap: () => setState(() => _color = c),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: hexColor(c),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: c == _color
                                ? resolved(context, AppColors.label)
                                : const Color(0x00000000),
                            width: 3,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const GroupFooter(
            'Geteilt wird nur dein geschätzter Promillewert und dein Limit, nicht was du trinkst. '
            'Eine Party läuft 24 Stunden.',
          ),
        ],
      ),
    );
  }
}
