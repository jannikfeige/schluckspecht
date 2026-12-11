import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../theme.dart';
import '../../ui/common.dart';
import '../calc.dart';
import '../tracker_controller.dart';

/// Ring im Stil der Fitness-Ringe: eine volle Runde ist das eigene Limit,
/// darüber beginnt eine zweite, rote Runde.
class PromilleRing extends StatelessWidget {
  const PromilleRing({super.key, required this.bac, required this.limit, this.size = 220});

  final double bac;
  final double limit;
  final double size;

  @override
  Widget build(BuildContext context) {
    final level = levelOf(bac, limit);
    final color = resolved(context, levelColor(level));
    final red = resolved(context, CupertinoColors.systemRed);
    final ratio = limit <= 0 ? 0.0 : bac / limit;
    return Semantics(
      label: 'Geschätzt ${formatPermille(bac)} Promille, Limit ${formatPermille(limit)} Promille',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: ratio),
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOutCubic,
          builder: (context, value, _) => CustomPaint(
            painter: _RingPainter(ratio: value, color: color, overColor: red),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MediaQuery.withNoTextScaling(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          formatPermille(bac),
                          style: TextStyle(
                            fontSize: size * 0.25,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                        Text(
                          '‰',
                          style: TextStyle(
                            fontSize: size * 0.11,
                            fontWeight: FontWeight.w600,
                            color: resolved(context, AppColors.secondaryLabel),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    'geschätzt',
                    style: AppText.footnote.copyWith(
                      color: resolved(context, AppColors.secondaryLabel),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.ratio, required this.color, required this.overColor});

  final double ratio;
  final Color color;
  final Color overColor;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.11;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: size.width / 2 - stroke / 2,
    );
    Paint arc(Color c) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = c;

    canvas.drawArc(rect, 0, math.pi * 2, false, arc(color.withValues(alpha: 0.18)));
    final lap1 = ratio.clamp(0.0, 1.0);
    final lap2 = (ratio - 1).clamp(0.0, 1.0);
    if (lap1 > 0.004) {
      canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * lap1, false, arc(color));
    }
    if (lap2 > 0.004) {
      // Schatten am Rundenanfang, damit man die zweite Runde erkennt.
      canvas.drawArc(
        rect,
        -math.pi / 2,
        math.pi * 2 * lap2,
        false,
        arc(overColor)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
      canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * lap2, false, arc(overColor));
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.ratio != ratio || old.color != color || old.overColor != overColor;
}
