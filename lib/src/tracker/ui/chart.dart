import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../theme.dart';
import '../../ui/common.dart';
import '../calc.dart';
import '../tracker_controller.dart';

const int _minuteMs = 60 * 1000;

/// Promillekurve des Abends mit Limit-Linie, Jetzt-Marke und gestrichelter Prognose.
class PromilleChart extends StatelessWidget {
  const PromilleChart({super.key, required this.snapshot, this.height = 200});

  final TrackerSnapshot snapshot;
  final double height;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    if (s.series.isEmpty) {
      return SizedBox(
        height: height * 0.6,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              'Sobald du etwas einträgst, siehst du hier deine Kurve.',
              textAlign: TextAlign.center,
              style: AppText.subheadline.copyWith(
                color: resolved(context, AppColors.secondaryLabel),
              ),
            ),
          ),
        ),
      );
    }
    return Semantics(
      label: 'Promillekurve, Höchstwert ${formatPermille(s.eveningPeak)} Promille',
      excludeSemantics: true,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _ChartPainter(
            snapshot: s,
            curve: resolved(context, CupertinoColors.systemMint),
            limit: resolved(context, CupertinoColors.systemOrange),
            grid: resolved(context, AppColors.separator),
            axis: resolved(context, AppColors.secondaryLabel),
            now: resolved(context, AppColors.tertiaryLabel),
            background: resolved(context, CupertinoColors.secondarySystemGroupedBackground),
          ),
        ),
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.snapshot,
    required this.curve,
    required this.limit,
    required this.grid,
    required this.axis,
    required this.now,
    required this.background,
  });

  final TrackerSnapshot snapshot;
  final Color curve;
  final Color limit;
  final Color grid;
  final Color axis;
  final Color now;
  final Color background;

  TextPainter _text(String text, Color color) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(fontSize: 11, color: color, fontFeatures: tabularFigures),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    const padL = 30.0;
    const padB = 20.0;
    const padT = 8.0;
    const padR = 6.0;
    final s = snapshot;
    final pts = s.series.points;
    final t0 = pts.first.t - 10 * _minuteMs;
    final t1 = math.max(pts.last.t, s.now) + 10 * _minuteMs;
    final yMax = math.max(math.max(s.eveningPeak * 1.15, s.limit * 1.2), 0.3);
    double x(int t) => padL + (t - t0) / (t1 - t0) * (size.width - padL - padR);
    double y(double v) => padT + (1 - v / yMax) * (size.height - padT - padB);

    // Raster
    final yStep = yMax > 1.2
        ? 0.5
        : yMax > 0.6
        ? 0.2
        : 0.1;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 0.5;
    for (var v = 0.0; v <= yMax + 1e-9; v += yStep) {
      canvas.drawLine(Offset(padL, y(v)), Offset(size.width - padR, y(v)), gridPaint);
      final tp = _text(formatPermille(v), axis);
      tp.paint(canvas, Offset(padL - 6 - tp.width, y(v) - tp.height / 2));
    }
    // Zeitachse: volle Stunden
    final spanH = (t1 - t0) / (60 * _minuteMs);
    final every = spanH > 16
        ? 4
        : spanH > 8
        ? 2
        : 1;
    final first = DateTime.fromMillisecondsSinceEpoch(t0);
    var hour = DateTime(
      first.year,
      first.month,
      first.day,
      first.hour,
    ).add(const Duration(hours: 1));
    while (hour.millisecondsSinceEpoch < t1) {
      if (hour.hour % every == 0) {
        final tp = _text(hour.hour.toString().padLeft(2, '0'), axis);
        tp.paint(
          canvas,
          Offset(x(hour.millisecondsSinceEpoch) - tp.width / 2, size.height - tp.height),
        );
      }
      hour = hour.add(const Duration(hours: 1));
    }

    // Limit-Linie (gestrichelt)
    final limitPaint = Paint()
      ..color = limit
      ..strokeWidth = 1.4;
    for (var xx = padL; xx < size.width - padR; xx += 7) {
      canvas.drawLine(
        Offset(xx, y(s.limit)),
        Offset(math.min(xx + 3.5, size.width - padR), y(s.limit)),
        limitPaint,
      );
    }

    // Kurve: Vergangenheit durchgezogen mit Fläche, Zukunft gestrichelt
    final step = math.max(1, pts.length ~/ 240);
    final thin = [
      for (var i = 0; i < pts.length; i++)
        if (i % step == 0 || i == pts.length - 1) pts[i],
    ];
    final nowPt = BacPoint(s.now, s.bac);
    final past = [...thin.where((p) => p.t <= s.now), nowPt];
    final future = [nowPt, ...thin.where((p) => p.t > s.now)];
    Path pathOf(List<BacPoint> list) {
      final path = Path();
      for (var i = 0; i < list.length; i++) {
        final o = Offset(x(list[i].t), y(list[i].bac));
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      return path;
    }

    if (past.length > 1) {
      final area = pathOf(past)
        ..lineTo(x(s.now), y(0))
        ..lineTo(x(past.first.t), y(0))
        ..close();
      canvas.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [curve.withValues(alpha: 0.35), curve.withValues(alpha: 0)],
          ).createShader(Offset.zero & size),
      );
      canvas.drawPath(
        pathOf(past),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeJoin = StrokeJoin.round
          ..color = curve,
      );
    }
    if (future.length > 1) {
      final metrics = pathOf(future).computeMetrics();
      final dash = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = curve.withValues(alpha: 0.75);
      for (final m in metrics) {
        for (var d = 0.0; d < m.length; d += 7) {
          canvas.drawPath(m.extractPath(d, math.min(d + 3.5, m.length)), dash);
        }
      }
    }
    // Jetzt
    canvas.drawLine(
      Offset(x(s.now), padT),
      Offset(x(s.now), size.height - padB),
      Paint()
        ..color = now
        ..strokeWidth = 1,
    );
    canvas.drawCircle(Offset(x(s.now), y(s.bac)), 5.5, Paint()..color = background);
    canvas.drawCircle(Offset(x(s.now), y(s.bac)), 4, Paint()..color = curve);
  }

  @override
  bool shouldRepaint(_ChartPainter old) => old.snapshot != snapshot || old.curve != curve;
}
