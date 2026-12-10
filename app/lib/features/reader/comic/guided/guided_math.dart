import 'dart:math' as math;
import 'package:flutter/widgets.dart' show Matrix4, Size;

import 'page_layout.dart';

/// Matriz que enquadra [rect] (normalizado na página) dentro de [viewport],
/// considerando que a página é desenhada com `BoxFit.contain`.
Matrix4 matrixForRect(NRect rect, Size viewport, double pageAspect, {double margin = 0.96, double maxScale = 8}) {
  if (rect.area >= 0.999) return Matrix4.identity();

  final double dispW, dispH, offX, offY;
  if (viewport.width / viewport.height > pageAspect) {
    dispH = viewport.height;
    dispW = dispH * pageAspect;
    offX = (viewport.width - dispW) / 2;
    offY = 0;
  } else {
    dispW = viewport.width;
    dispH = dispW / pageAspect;
    offX = 0;
    offY = (viewport.height - dispH) / 2;
  }

  final x = offX + rect.left * dispW;
  final y = offY + rect.top * dispH;
  final w = math.max(1.0, rect.width * dispW);
  final h = math.max(1.0, rect.height * dispH);

  final scale = (math.min(viewport.width / w, viewport.height / h) * margin).clamp(1.0, maxScale);
  final tx = viewport.width / 2 - scale * (x + w / 2);
  final ty = viewport.height / 2 - scale * (y + h / 2);

  return Matrix4.identity()
    ..translateByDouble(tx, ty, 0, 1)
    ..scaleByDouble(scale, scale, 1, 1);
}
