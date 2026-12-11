import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Dois anéis concêntricos: tempo por fora, páginas por dentro.
class GoalRingsPainter extends CustomPainter {
  GoalRingsPainter({
    required this.time,
    required this.pages,
    required this.timeColor,
    required this.pagesColor,
    required this.track,
    required this.stroke,
  });

  final double time;
  final double? pages;
  final Color timeColor;
  final Color pagesColor;
  final Color track;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outer = size.shortestSide / 2 - stroke / 2 - 0.5;
    _ring(canvas, center, outer, time, timeColor);
    if (pages case final p?) _ring(canvas, center, outer - stroke - 1.6, p, pagesColor);
  }

  void _ring(Canvas canvas, Offset center, double radius, double value, Color color) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, paint..color = track);
    if (value <= 0) return;
    final rect = Rect.fromCircle(center: center, radius: radius);
    if (value >= 1) {
      canvas.drawCircle(center, radius, paint..color = color);
    } else {
      canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * value, false, paint..color = color);
    }
  }

  @override
  bool shouldRepaint(GoalRingsPainter old) =>
      old.time != time ||
      old.pages != pages ||
      old.timeColor != timeColor ||
      old.pagesColor != pagesColor ||
      old.track != track ||
      old.stroke != stroke;
}
