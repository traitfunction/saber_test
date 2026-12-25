import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/tools/shape_pen.dart';
import 'package:saber/data/tools/smart_shape_recognizer.dart';

/// Ultra-lightweight 120fps GPU overlay for preset shapes while dragging.
///
/// Mirrors [ShapePen]'s exact 4-direction geometry, angle snapping, dashed line
/// style, and coordinate-axis options (`firstQuadrantAxes` / `axisTicks`).
class ShapePreviewOverlay extends StatelessWidget {
  const new({
    super.key,
    required this.previewListenable,
  });

  final ValueListenable<ShapeScreenPreview?> previewListenable;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: ValueListenableBuilder<ShapeScreenPreview?>(
          valueListenable: previewListenable,
          builder: (context, preview, _) {
            if (preview == null) return const SizedBox.shrink();
            return CustomPaint(
              painter: _ShapePreviewPainter(preview),
            );
          },
        ),
      ),
    );
  }
}

class ShapeScreenPreview {
  const new({
    required this.preset,
    required this.start,
    required this.end,
    required this.color,
    required this.strokeWidth,
    this.customTemplate,
  });

  final PresetShape preset;
  final Offset start;
  final Offset end;
  final Color color;
  final double strokeWidth;
  final CustomShapeTemplate? customTemplate;
}

class _ShapePreviewPainter extends CustomPainter {
  new(this.preview);

  final ShapeScreenPreview preview;

  @override
  void paint(Canvas canvas, Size size) {
    final start = preview.start;
    final end = ShapePen.snapEndpoint(
      start,
      preview.end,
      preset: preview.preset,
      enabled: ShapePen.angleSnap,
    );
    final rect = Rect.fromPoints(start, end);
    final paint = Paint()
      ..color = preview.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(1.0, preview.strokeWidth)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final dashed = ShapePen.dashed;

    if (preview.customTemplate != null) {
      final fitted = ShapePen.fitTemplateStrokesToRect(
        preview.customTemplate!,
        rect,
      );
      for (final pts in fitted) {
        if (pts.length < 2) continue;
        final path = Path()..moveTo(pts.first.dx, pts.first.dy);
        for (int i = 1; i < pts.length; i++) {
          path.lineTo(pts[i].dx, pts[i].dy);
        }
        canvas.drawPath(path, paint);
      }
      return;
    }

    void drawSeg(Offset a, Offset b) {
      if (!dashed) {
        canvas.drawLine(a, b, paint);
        return;
      }
      final len = (b - a).distance;
      if (len < 1) return;
      final dashLen = max(8.0, paint.strokeWidth * 2.8);
      final gapLen = max(6.0, paint.strokeWidth * 2.0);
      double d = 0;
      while (d < len) {
        final dEnd = min(len, d + dashLen);
        canvas.drawLine(
          Offset.lerp(a, b, d / len)!,
          Offset.lerp(a, b, dEnd / len)!,
          paint,
        );
        d += dashLen + gapLen;
      }
    }

    void drawPoly(List<Offset> pts, {bool closed = false}) {
      if (!dashed) {
        final path = Path()..moveTo(pts.first.dx, pts.first.dy);
        for (int i = 1; i < pts.length; i++) {
          path.lineTo(pts[i].dx, pts[i].dy);
        }
        if (closed) path.close();
        canvas.drawPath(path, paint);
        return;
      }
      for (int i = 0; i < pts.length - 1; i++) {
        drawSeg(pts[i], pts[i + 1]);
      }
      if (closed && pts.length >= 2) {
        drawSeg(pts.last, pts.first);
      }
    }

    switch (preview.preset) {
      case PresetShape.freeform:
        return;
      case PresetShape.line:
        drawSeg(start, end);
      case PresetShape.arrow:
        _drawArrow(canvas, start, end, paint, drawSeg, doubleEnded: false);
      case PresetShape.doubleArrow:
        _drawArrow(canvas, start, end, paint, drawSeg, doubleEnded: true);
      case PresetShape.rectangle:
        if (dashed) {
          drawPoly(
            [rect.topLeft, rect.topRight, rect.bottomRight, rect.bottomLeft],
            closed: true,
          );
        } else {
          final radius = ShapePen.rectCornerRadius > 0
              ? min(
                  ShapePen.rectCornerRadius,
                  min(rect.width, rect.height) * 0.45,
                )
              : paint.strokeWidth / 4;
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, Radius.circular(radius)),
            paint,
          );
        }
      case PresetShape.circle:
        final radius = max(1.0, (end - start).distance / 2);
        final center = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
        if (dashed) {
          drawPoly([
            for (int i = 0; i <= 36; i++)
              Offset(
                center.dx + radius * cos(i / 36 * 2 * pi),
                center.dy + radius * sin(i / 36 * 2 * pi),
              ),
          ]);
        } else {
          canvas.drawCircle(center, radius, paint);
        }
        if (ShapePen.shapeCenterGuide) {
          final g = Paint()
            ..color = paint.color.withValues(alpha: 0.45)
            ..strokeWidth = 1.2;
          canvas
            ..drawLine(center - const Offset(8, 0), center + const Offset(8, 0), g)
            ..drawLine(center - const Offset(0, 8), center + const Offset(0, 8), g);
        }
      case PresetShape.oval:
        if (dashed) {
          final rx = max(1.0, rect.width / 2);
          final ry = max(1.0, rect.height / 2);
          drawPoly([
            for (int i = 0; i <= 48; i++)
              Offset(
                rect.center.dx + rx * cos(i / 48 * 2 * pi),
                rect.center.dy + ry * sin(i / 48 * 2 * pi),
              ),
          ]);
        } else {
          canvas.drawOval(rect, paint);
        }
        if (ShapePen.shapeCenterGuide) {
          final c = rect.center;
          final g = Paint()
            ..color = paint.color.withValues(alpha: 0.45)
            ..strokeWidth = 1.2;
          canvas
            ..drawLine(c - const Offset(8, 0), c + const Offset(8, 0), g)
            ..drawLine(c - const Offset(0, 8), c + const Offset(0, 8), g);
        }
      case PresetShape.triangle:
        drawPoly(
          [Offset(rect.center.dx, rect.top), rect.bottomRight, rect.bottomLeft],
          closed: true,
        );
      case PresetShape.rightTriangle:
        final corner = Offset(start.dx, end.dy);
        drawPoly([start, corner, end], closed: true);
      case PresetShape.diamond:
        drawPoly([
          Offset(rect.center.dx, rect.top),
          Offset(rect.right, rect.center.dy),
          Offset(rect.center.dx, rect.bottom),
          Offset(rect.left, rect.center.dy),
        ], closed: true);
      case PresetShape.coordinate:
        _drawCoordinate(canvas, start, end, paint);
      case PresetShape.brace:
        _drawBrace(canvas, start, end, paint);
    }
  }

  void _drawArrow(
    Canvas canvas,
    Offset start,
    Offset end,
    Paint paint,
    void Function(Offset, Offset) drawSeg, {
    required bool doubleEnded,
  }) {
    final delta = end - start;
    final len = delta.distance;
    drawSeg(start, end);
    if (len < 4) return;
    final dir = delta / len;
    final head = (len * 0.24 * ShapePen.arrowHeadScale).clamp(8.0, 42.0);
    const angle = 0.45;
    final c = cos(angle);
    final s = sin(angle);
    Offset rot(Offset v, double ss) =>
        Offset(v.dx * c - v.dy * ss, v.dx * ss + v.dy * c);
    canvas.drawLine(end, end - rot(dir, s) * head, paint);
    canvas.drawLine(end, end - rot(dir, -s) * head, paint);
    if (doubleEnded) {
      canvas.drawLine(start, start + rot(dir, s) * head, paint);
      canvas.drawLine(start, start + rot(dir, -s) * head, paint);
    }
  }

  void _drawCoordinate(Canvas canvas, Offset start, Offset end, Paint paint) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final xSign = dx >= 0 ? 1.0 : -1.0;
    final ySign = dy >= 0 ? 1.0 : -1.0;
    final head = (min(dx.abs(), dy.abs()) * 0.14).clamp(8.0, 18.0);

    final origin = ShapePen.firstQuadrantAxes
        ? start
        : Offset(start.dx + dx * 0.25, start.dy + dy * 0.25);
    final xTail = ShapePen.firstQuadrantAxes
        ? origin
        : Offset(start.dx, origin.dy);
    final xTip = Offset(end.dx, origin.dy);
    final yTail = ShapePen.firstQuadrantAxes
        ? origin
        : Offset(origin.dx, start.dy);
    final yTip = Offset(origin.dx, end.dy);

    canvas
      ..drawLine(xTail, xTip, paint)
      ..drawLine(xTip, xTip + Offset(-xSign * head, -head * 0.55), paint)
      ..drawLine(xTip, xTip + Offset(-xSign * head, head * 0.55), paint)
      ..drawLine(yTail, yTip, paint)
      ..drawLine(yTip, yTip + Offset(-head * 0.55, -ySign * head), paint)
      ..drawLine(yTip, yTip + Offset(head * 0.55, -ySign * head), paint);

    if (ShapePen.axisTicks) {
      final tickHalf = max(3.5, paint.strokeWidth * 1.4);
      final count = ShapePen.axisTickCount.clamp(2, 12);
      final xSpan = xTip.dx - origin.dx;
      final ySpan = yTip.dy - origin.dy;
      for (int i = 1; i <= count; i++) {
        final t = i / (count + 1);
        final tx = origin.dx + xSpan * t;
        canvas.drawLine(
          Offset(tx, origin.dy - tickHalf),
          Offset(tx, origin.dy + tickHalf),
          paint,
        );
        final ty = origin.dy + ySpan * t;
        canvas.drawLine(
          Offset(origin.dx - tickHalf, ty),
          Offset(origin.dx + tickHalf, ty),
          paint,
        );
      }
      if (!ShapePen.firstQuadrantAxes) {
        final negCount = max(1, count ~/ 3);
        for (int i = 1; i <= negCount; i++) {
          final t = i / (negCount + 1);
          final ntx = origin.dx + (xTail.dx - origin.dx) * t;
          canvas.drawLine(
            Offset(ntx, origin.dy - tickHalf),
            Offset(ntx, origin.dy + tickHalf),
            paint,
          );
          final nty = origin.dy + (yTail.dy - origin.dy) * t;
          canvas.drawLine(
            Offset(origin.dx - tickHalf, nty),
            Offset(origin.dx + tickHalf, nty),
            paint,
          );
        }
      }
    }
  }

  void _drawBrace(Canvas canvas, Offset start, Offset end, Paint paint) {
    final top = min(start.dy, end.dy);
    final bottom = max(start.dy, end.dy);
    final h = bottom - top;
    final midY = (top + bottom) / 2;
    final midX = (start.dx + end.dx) / 2;
    final r = (h * 0.1).clamp(4.0, 18.0);
    final openSign = end.dx >= start.dx ? 1.0 : -1.0;
    final path = Path()
      ..moveTo(end.dx, top)
      ..lineTo(midX + openSign * r * 0.2, top)
      ..lineTo(midX, top + r)
      ..lineTo(midX, midY - r)
      ..lineTo(start.dx, midY)
      ..lineTo(midX, midY + r)
      ..lineTo(midX, bottom - r)
      ..lineTo(midX + openSign * r * 0.2, bottom)
      ..lineTo(end.dx, bottom);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ShapePreviewPainter oldDelegate) =>
      oldDelegate.preview.preset != preview.preset ||
      oldDelegate.preview.customTemplate?.id != preview.customTemplate?.id ||
      oldDelegate.preview.start != preview.start ||
      oldDelegate.preview.end != preview.end ||
      oldDelegate.preview.color != preview.color ||
      oldDelegate.preview.strokeWidth != preview.strokeWidth;
}
