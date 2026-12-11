import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../theme.dart';
import '../../ui/common.dart';
import '../tracker_controller.dart';
import 'promille_page.dart';
import 'sheets.dart';

bool get _isApple => defaultTargetPlatform == TargetPlatform.iOS;

Future<bool> _open(Uri uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// Reiter „Heimweg“: Wann wieder fahrtüchtig (Schätzung), nach Hause, Hilfe holen.
class HomewayPage extends StatefulWidget {
  const HomewayPage({super.key, required this.tracker});

  final TrackerController tracker;

  @override
  State<HomewayPage> createState() => _HomewayPageState();
}

class _HomewayPageState extends State<HomewayPage> {
  Timer? _tick;
  bool _sharing = false;

  TrackerController get _t => widget.tracker;

  @override
  void initState() {
    super.initState();
    unawaited(_t.load());
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _editProfile() async {
    final p = await showProfileSheet(context, current: _t.profile, first: _t.profile == null);
    if (p != null) _t.saveProfile(p);
  }

  Future<void> _routeHome() async {
    final address = _t.profile?.homeAddress ?? '';
    if (address.isEmpty) return _editProfile();
    final uri = _isApple
        ? Uri.https('maps.apple.com', '/', {'daddr': address, 'dirflg': 'w'})
        : Uri.https('www.google.com', '/maps/dir/', {
            'api': '1',
            'destination': address,
            'travelmode': 'walking',
          });
    if (!await _open(uri) && mounted) showToast(context, 'Karten-App nicht verfügbar', error: true);
  }

  Future<void> _taxi() async {
    final uri = _isApple
        ? Uri.https('maps.apple.com', '/', {'q': 'Taxi'})
        : Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': 'Taxi'});
    if (!await _open(uri) && mounted) showToast(context, 'Karten-App nicht verfügbar', error: true);
  }

  Future<void> _call(String number) async {
    final clean = number.replaceAll(RegExp(r'[^\d+]'), '');
    if (!await _open(Uri(scheme: 'tel', path: clean)) && mounted) {
      showToast(context, 'Anrufen geht hier nicht', error: true);
    }
  }

  Future<void> _shareLocation() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) showToast(context, 'Standort nicht freigegeben', error: true);
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
      final lat = pos.latitude.toStringAsFixed(5);
      final lon = pos.longitude.toStringAsFixed(5);
      final url = Uri.https('maps.apple.com', '/', {'ll': '$lat,$lon', 'q': 'Hier bin ich'});
      await SharePlus.instance.share(
        ShareParams(text: 'Hier bin ich gerade: $url', subject: 'Mein Standort'),
      );
    } catch (_) {
      if (mounted) showToast(context, 'Standort nicht verfügbar', error: true);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _t,
      builder: (context, _) {
        final c = _t.compute();
        final p = _t.profile;
        final secondary = resolved(context, AppColors.secondaryLabel);
        String when(int t) => c == null || c.alcoholic.isEmpty || t <= c.now + 60000
            ? 'jetzt'
            : 'ca. ${relDayText(t, c.now)}';
        return CupertinoPageScaffold(
          backgroundColor: resolved(context, AppColors.background),
          child: CustomScrollView(
            slivers: [
              CupertinoSliverNavigationBar(
                largeTitle: const Text('Heimweg'),
                // Durchscheinend: Inhalt läuft unscharf darunter (Scroll-Kanten-Effekt).
                backgroundColor: resolved(context, AppColors.background).withValues(alpha: 0.72),
                border: null,
              ),
              SliverSafeArea(
                top: false,
                sliver: SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                  sliver: SliverList.list(
                    children: [
                      Text('Sicher ankommen', style: AppText.footnote.copyWith(color: secondary)),
                      const SizedBox(height: 12),
                      GroupCard(
                        child: Column(
                          children: [
                            CupertinoListTile(
                              title: const Text('Unter 0,5 ‰'),
                              additionalInfo: Text(c == null ? '–' : when(c.under05)),
                            ),
                            const RowDivider(),
                            CupertinoListTile(
                              title: const Text('Wieder bei 0,0 ‰'),
                              additionalInfo: Text(c == null ? '–' : when(c.sober)),
                            ),
                          ],
                        ),
                      ),
                      GroupFooter(
                        c == null
                            ? 'Richte im Reiter „Promille“ dein Profil ein, dann rechnen wir mit.'
                            : 'Geschätzt. Fahranfänger und alle unter 21 dürfen in Deutschland gar '
                                  'nicht trinken und fahren.',
                      ),
                      const SizedBox(height: 22),
                      GroupCard(
                        child: Column(
                          children: [
                            ActionRow(
                              icon: CupertinoIcons.house_fill,
                              iconColor: AppColors.accent,
                              title: 'Nach Hause navigieren',
                              subtitle: (p?.homeAddress ?? '').isEmpty
                                  ? 'Adresse im Profil hinterlegen'
                                  : p!.homeAddress,
                              onTap: _routeHome,
                            ),
                            const RowDivider(indent: 58),
                            ActionRow(
                              icon: CupertinoIcons.car_fill,
                              iconColor: AppColors.accent,
                              title: 'Taxi in der Nähe',
                              subtitle: 'Öffnet Karten',
                              onTap: _taxi,
                            ),
                            const RowDivider(indent: 58),
                            ActionRow(
                              icon: CupertinoIcons.location_fill,
                              iconColor: AppColors.accent,
                              title: 'Standort teilen',
                              subtitle: 'Schick jemandem, wo du gerade bist',
                              onTap: _shareLocation,
                              trailing: _sharing ? const CupertinoActivityIndicator() : null,
                            ),
                            const RowDivider(indent: 58),
                            ActionRow(
                              icon: CupertinoIcons.phone_fill,
                              iconColor: AppColors.accent,
                              title: (p?.contactName ?? '').isEmpty
                                  ? 'Vertrauensperson anrufen'
                                  : '${p!.contactName} anrufen',
                              subtitle: (p?.contactPhone ?? '').isEmpty
                                  ? 'Nummer im Profil hinterlegen'
                                  : p!.contactPhone,
                              onTap: (p?.contactPhone ?? '').isEmpty
                                  ? _editProfile
                                  : () => _call(p!.contactPhone),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Center(
                        child: CupertinoButton(
                          onPressed: () => _call('112'),
                          child: Text(
                            'Im Notfall: 112',
                            style: TextStyle(color: resolved(context, AppColors.danger)),
                          ),
                        ),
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
}
