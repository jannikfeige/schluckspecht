import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../geo.dart';
import '../theme.dart';

/// Die Kompassrose mit Zielnadel.
///
/// [heading] ist die Richtung, in die das Handy zeigt; [bearing] die Peilung
/// zum Ziel (beides Grad ab Nord). Beide Werte werden weich nachgeführt, damit
/// die Nadel nicht zittert und beim Sprung über 0°/360° nicht einmal herumwirbelt.
class CompassDial extends StatefulWidget {
  const CompassDial({
    super.key,
    required this.heading,
    required this.bearing,
    this.onTarget = false,
    this.searching = false,
  });

  final double heading;

  /// `null` = kein Ziel (Nadel ausgeblendet).
  final double? bearing;

  /// Handy zeigt aufs Ziel: alles leuchtet gold.
  final bool onTarget;

  /// Suche läuft: Nadel kreist.
  final bool searching;

  @override
  State<CompassDial> createState() => _CompassDialState();
}

class _CompassDialState extends State<CompassDial> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _DialState _state = _DialState();
  Duration _lastTick = Duration.zero;

  /// Zeitkonstante der Glättung in Sekunden.
  static const double _tau = 0.12;

  @override
  void initState() {
    super.initState();
    _state
      ..heading = widget.heading
      ..bearing = widget.bearing ?? 0
      ..needle = widget.bearing == null ? 0 : angleDelta(widget.heading, widget.bearing!)
      ..needleOpacity = widget.bearing == null ? 0 : 1
      ..glow = widget.onTarget ? 1 : 0;
    _ticker = createTicker(_onTick);
    _ensureTicking();
  }

  @override
  void didUpdateWidget(CompassDial oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bearing == null && widget.bearing != null) {
      _state.bearing = widget.bearing!;
    }
    _ensureTicking();
  }

  void _ensureTicking() {
    if (!_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 1 / 60
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.0, 0.1);
    _lastTick = elapsed;
    final k = 1 - math.exp(-dt / _tau);

    final headingDelta = angleDelta(_state.heading, widget.heading);
    _state.heading = normalizeDegrees(_state.heading + headingDelta * k);

    final targetBearing = widget.bearing;
    var bearingDelta = 0.0;
    if (targetBearing != null) {
      bearingDelta = angleDelta(_state.bearing, targetBearing);
      _state.bearing = normalizeDegrees(_state.bearing + bearingDelta * k);
    }

    // Nadelwinkel relativ zum Bildschirm: beim Suchen kreisen, sonst aufs Ziel.
    var needleDelta = 0.0;
    if (widget.searching) {
      _state.needle = normalizeDegrees(_state.needle + 240 * dt);
    } else if (targetBearing != null) {
      needleDelta = angleDelta(_state.needle, angleDelta(_state.heading, _state.bearing));
      _state.needle = normalizeDegrees(_state.needle + needleDelta * math.min(1, k * 1.6));
    }

    final wantOpacity = targetBearing == null && !widget.searching ? 0.0 : 1.0;
    _state.needleOpacity += (wantOpacity - _state.needleOpacity) * k;
    final wantGlow = widget.onTarget ? 1.0 : 0.0;
    _state.glow += (wantGlow - _state.glow) * k * 0.8;
    _state.searching = widget.searching;
    _state.notify();

    final settled =
        !widget.searching &&
        headingDelta.abs() < 0.05 &&
        bearingDelta.abs() < 0.05 &&
        needleDelta.abs() < 0.05 &&
        (_state.needleOpacity - wantOpacity).abs() < 0.01 &&
        (_state.glow - wantGlow).abs() < 0.01;
    if (settled) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bearing = widget.bearing;
    final String label;
    if (widget.searching) {
      label = 'Kompass, Ziel wird gesucht';
    } else if (bearing == null) {
      label = 'Kompass, kein Ziel';
    } else {
      final relative = angleDelta(widget.heading, bearing).round();
      label = widget.onTarget
          ? 'Kompass, Ziel liegt geradeaus'
          : relative.abs() > 135
          ? 'Kompass, Ziel liegt hinter dir'
          : 'Kompass, Ziel ${relative.abs()} Grad ${relative > 0 ? 'rechts' : 'links'}';
    }
    return Semantics(
      label: label,
      image: true,
      child: RepaintBoundary(
        child: CustomPaint(painter: _DialPainter(_state), child: const SizedBox.expand()),
      ),
    );
  }
}

class _DialState extends ChangeNotifier {
  double heading = 0;
  double bearing = 0;

  /// Winkel der Nadel relativ zum oberen Bildschirmrand.
  double needle = 0;
  double needleOpacity = 0;
  double glow = 0;
  bool searching = false;

  void notify() => notifyListeners();
}

class _DialPainter extends CustomPainter {
  _DialPainter(this.state) : super(repaint: state);

  final _DialState state;

  static final Map<String, TextPainter> _labelCache = {};

  TextPainter _label(String text, Color color, double rawSize) {
    // Auf ganze Pixel runden: Die Größe ändert sich beim Layout-Animieren stetig,
    // sonst wüchse der Cache mit jedem Frame.
    final size = rawSize.roundToDouble();
    final key = '$text|${color.toARGB32()}|$size';
    if (_labelCache.length > 96 && !_labelCache.containsKey(key)) _labelCache.clear();
    return _labelCache.putIfAbsent(key, () {
      return TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontSize: size,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.5,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    });
  }

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    final center = size.center(Offset.zero);
    final radius = side / 2 - 10;
    if (radius <= 20) return;

    final ringColor = Color.lerp(AppColors.accent, AppColors.gold, state.glow)!;

    // Hintergrundscheibe
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Color.lerp(const Color(0xFF1A1A20), const Color(0xFF2A2210), state.glow)!,
            const Color(0xFF0C0C0F),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );

    // Leuchtender Außenring
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..color = ringColor.withValues(alpha: 0.18 + 0.25 * state.glow)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = ringColor,
    );

    // Drehende Skala: Norden der Skala zeigt immer nach geografisch Nord.
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-toRadians(state.heading));

    final minorTick = Paint()
      ..color = AppColors.faint
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    final majorTick = Paint()
      ..color = AppColors.muted
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var deg = 0; deg < 360; deg += 5) {
      final major = deg % 30 == 0;
      final length = major ? radius * 0.085 : radius * 0.045;
      final a = toRadians(deg.toDouble());
      final outer = radius - 9;
      final dir = Offset(math.sin(a), -math.cos(a));
      canvas.drawLine(dir * outer, dir * (outer - length), major ? majorTick : minorTick);
    }

    final labelSize = (radius * 0.12).clamp(11.0, 22.0);
    const cardinals = {'N': 0, 'O': 90, 'S': 180, 'W': 270};
    cardinals.forEach((text, deg) {
      final painter = _label(text, text == 'N' ? AppColors.accent : AppColors.text, labelSize);
      canvas.save();
      canvas.rotate(toRadians(deg.toDouble()));
      painter.paint(canvas, Offset(-painter.width / 2, -(radius - 13 - radius * 0.085)));
      canvas.restore();
    });
    canvas.restore();

    // Feste Markierung oben: hier zeigt das Handy hin.
    final lubber = Path()
      ..moveTo(center.dx, center.dy - radius + 16)
      ..lineTo(center.dx - 7, center.dy - radius - 2)
      ..lineTo(center.dx + 7, center.dy - radius - 2)
      ..close();
    canvas.drawPath(lubber, Paint()..color = AppColors.text);

    // Zielnadel
    if (state.needleOpacity > 0.01) {
      _paintNeedle(
        canvas,
        center,
        radius,
        toRadians(state.needle),
        state.needleOpacity,
        state.glow,
      );

      // Zielpunkt auf dem Ring
      if (!state.searching) {
        final a = toRadians(angleDelta(state.heading, state.bearing));
        final dir = Offset(math.sin(a), -math.cos(a));
        canvas.drawCircle(
          center + dir * (radius - 1),
          5,
          Paint()..color = ringColor.withValues(alpha: state.needleOpacity),
        );
      }
    }

    // Nabe
    canvas.drawCircle(center, radius * 0.075, Paint()..color = const Color(0xFF0B0B0E));
    canvas.drawCircle(
      center,
      radius * 0.075,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = ringColor.withValues(alpha: 0.9),
    );
    canvas.drawCircle(center, radius * 0.025, Paint()..color = AppColors.text);
  }

  void _paintNeedle(
    Canvas canvas,
    Offset center,
    double radius,
    double angle,
    double opacity,
    double glow,
  ) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);

    final tip = radius * 0.66;
    final tail = radius * 0.42;
    final width = radius * 0.085;

    final front = Path()
      ..moveTo(0, -tip)
      ..lineTo(width, 0)
      ..lineTo(-width, 0)
      ..close();
    final back = Path()
      ..moveTo(width, 0)
      ..lineTo(0, tail)
      ..lineTo(-width, 0)
      ..close();

    final frontColor = Color.lerp(AppColors.accent, AppColors.gold, glow)!;
    final frontDeep = Color.lerp(AppColors.accentDeep, const Color(0xFFC98A0E), glow)!;

    canvas.drawPath(
      front,
      Paint()
        ..color = frontColor.withValues(alpha: 0.35 * opacity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.drawPath(
      front,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            frontColor.withValues(alpha: opacity),
            frontColor.withValues(alpha: opacity),
            frontDeep.withValues(alpha: opacity),
            frontDeep.withValues(alpha: opacity),
          ],
          stops: const [0, 0.5, 0.5, 1],
        ).createShader(Rect.fromLTRB(-width, -tip, width, 0)),
    );
    canvas.drawPath(
      back,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            const Color(0xFF4A4A55).withValues(alpha: opacity),
            const Color(0xFF4A4A55).withValues(alpha: opacity),
            const Color(0xFF2E2E36).withValues(alpha: opacity),
            const Color(0xFF2E2E36).withValues(alpha: opacity),
          ],
          stops: const [0, 0.5, 0.5, 1],
        ).createShader(Rect.fromLTRB(-width, 0, width, tail)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DialPainter oldDelegate) => oldDelegate.state != state;
}
