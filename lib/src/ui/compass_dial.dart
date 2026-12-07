import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/scheduler.dart';

import '../geo.dart';
import '../theme.dart';

/// Die Kompassrose mit Zielnadel, im Stil der iOS-Kompass-App.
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

  /// Handy zeigt aufs Ziel: Nadel und Bogen werden grün.
  final bool onTarget;

  /// Suche läuft: Kreisel in der Mitte statt Nadel.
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
      ..needleOpacity = widget.bearing == null || widget.searching ? 0 : 1
      ..glow = widget.onTarget ? 1 : 0;
    _ticker = createTicker(_onTick);
    _ensureTicking();
  }

  @override
  void didUpdateWidget(CompassDial oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bearing == null && widget.bearing != null) {
      _state.bearing = widget.bearing!;
      _state.needle = angleDelta(_state.heading, widget.bearing!);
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
    var needleDelta = 0.0;
    if (targetBearing != null) {
      bearingDelta = angleDelta(_state.bearing, targetBearing);
      _state.bearing = normalizeDegrees(_state.bearing + bearingDelta * k);
      // Nadelwinkel relativ zum Bildschirm.
      needleDelta = angleDelta(_state.needle, angleDelta(_state.heading, _state.bearing));
      _state.needle = normalizeDegrees(_state.needle + needleDelta * math.min(1, k * 1.6));
    }

    final wantOpacity = targetBearing == null || widget.searching ? 0.0 : 1.0;
    _state.needleOpacity += (wantOpacity - _state.needleOpacity) * k;
    final wantGlow = widget.onTarget ? 1.0 : 0.0;
    _state.glow += (wantGlow - _state.glow) * k * 0.8;
    _state.notify();

    final settled =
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
    final colors = _DialColors(
      label: AppColors.resolve(AppColors.label, context),
      secondary: AppColors.resolve(AppColors.secondaryLabel, context),
      tertiary: AppColors.resolve(AppColors.tertiaryLabel, context),
      accent: AppColors.resolve(AppColors.accent, context),
      onTarget: AppColors.resolve(AppColors.onTarget, context),
      north: AppColors.resolve(AppColors.north, context),
      background: AppColors.resolve(AppColors.background, context),
    );
    return Semantics(
      label: label,
      image: true,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              painter: _DialPainter(_state, colors),
              child: const SizedBox.expand(),
            ),
          ),
          if (widget.searching) const Center(child: CupertinoActivityIndicator(radius: 14)),
        ],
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

  void notify() => notifyListeners();
}

@immutable
class _DialColors {
  const _DialColors({
    required this.label,
    required this.secondary,
    required this.tertiary,
    required this.accent,
    required this.onTarget,
    required this.north,
    required this.background,
  });

  final Color label;
  final Color secondary;
  final Color tertiary;
  final Color accent;
  final Color onTarget;
  final Color north;
  final Color background;

  @override
  bool operator ==(Object other) =>
      other is _DialColors &&
      other.label == label &&
      other.secondary == secondary &&
      other.tertiary == tertiary &&
      other.accent == accent &&
      other.onTarget == onTarget &&
      other.north == north &&
      other.background == background;

  @override
  int get hashCode => Object.hash(label, secondary, tertiary, accent, onTarget, north, background);
}

class _DialPainter extends CustomPainter {
  _DialPainter(this.state, this.colors) : super(repaint: state);

  final _DialState state;
  final _DialColors colors;

  static final Map<String, TextPainter> _labelCache = {};

  TextPainter _label(String text, Color color, double rawSize, FontWeight weight) {
    // Auf ganze Pixel runden: Die Größe ändert sich beim Layout-Animieren stetig,
    // sonst wüchse der Cache mit jedem Frame.
    final size = rawSize.roundToDouble();
    final key = '$text|${color.toARGB32()}|$size|${weight.value}';
    if (_labelCache.length > 160 && !_labelCache.containsKey(key)) _labelCache.clear();
    return _labelCache.putIfAbsent(key, () {
      return TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontSize: size,
            fontWeight: weight,
            fontFeatures: tabularFigures,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    });
  }

  /// Richtung zum Winkel [deg] (0 = oben, im Uhrzeigersinn).
  static Offset _dir(double deg) {
    final a = toRadians(deg);
    return Offset(math.sin(a), -math.cos(a));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    final center = size.center(Offset.zero);
    final radius = side / 2 - 2;
    if (radius <= 30) return;

    final tickOuter = radius * 0.82;
    final tickLength = radius * 0.085;
    final tickMid = tickOuter - tickLength / 2;
    final targetColor = Color.lerp(colors.accent, colors.onTarget, state.glow)!;

    // Bogen von der Blickrichtung bis zum Ziel – wie beim Kurs-Merken in Apples Kompass.
    if (state.needleOpacity > 0.01) {
      final sweep = toRadians(state.needle);
      if (sweep.abs() > 0.001) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: tickMid),
          -math.pi / 2,
          sweep,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = tickLength
            ..color = targetColor.withValues(alpha: 0.45 * state.needleOpacity),
        );
      }
    }

    // Drehende Skala: Norden der Skala zeigt immer nach geografisch Nord.
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-toRadians(state.heading));

    final minorTick = Paint()
      ..color = colors.tertiary
      ..strokeWidth = math.max(1, radius * 0.006);
    final majorTick = Paint()
      ..color = colors.label
      ..strokeWidth = math.max(2, radius * 0.013);
    for (var deg = 0; deg < 360; deg += 2) {
      final major = deg % 30 == 0;
      final dir = _dir(deg.toDouble());
      canvas.drawLine(
        dir * tickOuter,
        dir * (tickOuter - tickLength),
        major ? majorTick : minorTick,
      );
    }

    // Rotes Dreieck außen über Nord.
    final northMark = Path()
      ..moveTo(0, -(radius * 0.885))
      ..lineTo(-radius * 0.035, -(radius * 0.84))
      ..lineTo(radius * 0.035, -(radius * 0.84))
      ..close();
    canvas.drawPath(northMark, Paint()..color = colors.north);
    canvas.restore();

    // Gradzahlen außen, Himmelsrichtungen innen – aufrecht wie bei Apple, damit lesbar.
    final numberSize = (radius * 0.072).clamp(9.0, 16.0);
    for (var deg = 0; deg < 360; deg += 30) {
      final painter = _label('$deg', colors.secondary, numberSize, FontWeight.w400);
      final at = center + _dir(deg - state.heading) * (radius * 0.885 + painter.height * 0.45);
      painter.paint(canvas, at - Offset(painter.width / 2, painter.height / 2));
    }
    final cardinalSize = (radius * 0.14).clamp(12.0, 30.0);
    const cardinals = {'N': 0, 'O': 90, 'S': 180, 'W': 270};
    cardinals.forEach((text, deg) {
      final painter = _label(
        text,
        text == 'N' ? colors.north : colors.label,
        cardinalSize,
        FontWeight.w500,
      );
      final r = tickOuter - tickLength - radius * 0.05 - painter.height / 2;
      final at = center + _dir(deg - state.heading) * r;
      painter.paint(canvas, at - Offset(painter.width / 2, painter.height / 2));
    });

    // Feste Linie oben: hier zeigt das Handy hin.
    canvas.drawLine(
      center + const Offset(0, -1) * (tickOuter - tickLength * 1.6),
      center + const Offset(0, -1) * (tickOuter + radius * 0.05),
      Paint()
        // Auf Kurs übernimmt der grüne Zielpunkt die Stelle der Linie.
        ..color = colors.label.withValues(alpha: 1 - 0.85 * state.glow * state.needleOpacity)
        ..strokeWidth = math.max(3, radius * 0.02)
        ..strokeCap = StrokeCap.round,
    );

    // Zielnadel und Zielpunkt auf dem Ring.
    if (state.needleOpacity > 0.01) {
      final opacity = state.needleOpacity;
      _paintNeedle(canvas, center, radius, toRadians(state.needle), targetColor, opacity);
      canvas.drawCircle(
        center + _dir(state.needle) * tickMid,
        tickLength * 0.62,
        Paint()..color = targetColor.withValues(alpha: opacity),
      );
      canvas.drawCircle(
        center + _dir(state.needle) * tickMid,
        tickLength * 0.62,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = colors.background.withValues(alpha: opacity),
      );
    }

    // Nabe
    canvas.drawCircle(center, radius * 0.04, Paint()..color = colors.label);
    canvas.drawCircle(center, radius * 0.018, Paint()..color = colors.background);
  }

  void _paintNeedle(
    Canvas canvas,
    Offset center,
    double radius,
    double angle,
    Color color,
    double opacity,
  ) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);

    final tip = radius * 0.44;
    final tail = radius * 0.15;
    final width = radius * 0.042;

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
    canvas.drawPath(front, Paint()..color = color.withValues(alpha: opacity));
    canvas.drawPath(back, Paint()..color = colors.tertiary.withValues(alpha: opacity));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DialPainter oldDelegate) =>
      oldDelegate.state != state || oldDelegate.colors != colors;
}
