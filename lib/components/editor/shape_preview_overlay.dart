import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/tools/shape_pen.dart';

/// Ultra-lightweight 120fps GPU overlay for preset shapes while dragging.
///
/// Draws directly with native [Canvas.drawLine] / [Canvas.drawRect] /
/// [Canvas.drawCircle] / [Canvas.drawOval] / [Canvas.drawPath] (`stroke` mode)
/// instead of re-tessellating `perfect_freehand` outlines and repainting the
/// entire page on every pointer move.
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
  });

  final PresetShape preset;
  final Offset start;
  final Offset end;
  final Color color;
  final double strokeWidth;
}

class _ShapePreviewPainter extends CustomPainter {
  new(this.preview);

  final ShapeScreenPreview preview;

  @override
  void paint(Canvas canvas, Size size) {
    final start = preview.start;
    final end = preview.end;
    final rect = Rect.fromPoints(start, end);
    final paint = Paint()
      ..color = preview.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(1.0, preview.strokeWidth)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (preview.preset) {
      case PresetShape.freeform:
        return;
      case PresetShape.line:
        canvas.drawLine(start, end, paint);
      case PresetShape.arrow:
        _drawArrow(canvas, start, end, paint, doubleEnded: false);
      case PresetShape.doubleArrow:
        _drawArrow(canvas, start, end, paint, doubleEnded: true);
      case PresetShape.rectangle:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            rect,
            Radius.circular(paint.strokeWidth / 4),
          ),
          paint,
        );
      case PresetShape.circle:
        final radius = (end - start).distance / 2;
        final center = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
        canvas.drawCircle(center, max(1.0, radius), paint);
      case PresetShape.oval:
        canvas.drawOval(rect, paint);
      case PresetShape.triangle:
        final path = Path()
          ..moveTo(rect.center.dx, rect.top)
          ..lineTo(rect.right, rect.bottom)
          ..lineTo(rect.left, rect.bottom)
          ..close();
        canvas.drawPath(path, paint);
      case PresetShape.rightTriangle:
        final path = Path()
          ..moveTo(rect.left, rect.top)
          ..lineTo(rect.left, rect.bottom)
          ..lineTo(rect.right, rect.bottom)
          ..close();
        canvas.drawPath(path, paint);
      case PresetShape.diamond:
        final path = Path()
          ..moveTo(rect.center.dx, rect.top)
          ..lineTo(rect.right, rect.center.dy)
          ..lineTo(rect.center.dx, rect.bottom)
          ..lineTo(rect.left, rect.center.dy)
          ..close();
        canvas.drawPath(path, paint);
      case PresetShape.coordinate:
        _drawCoordinate(canvas, rect, paint);
      case PresetShape.brace:
        _drawLeftBrace(canvas, rect, paint);
    }
  }

  void _drawArrow(
    Canvas canvas,
    Offset start,
    Offset end,
    Paint paint, {
    required bool doubleEnded,
  }) {
    final delta = end - start;
    final len = delta.distance;
    canvas.drawLine(start, end, paint);
    if (len < 4) return;
    final dir = delta / len;
    final head = (len * 0.24).clamp(10.0, 28.0);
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

  void _drawCoordinate(Canvas canvas, Rect rect, Paint paint) {
    final yMid = rect.top + rect.height * 0.65;
    final xMid = rect.left + rect.width * 0.22;
    final head = (min(rect.width, rect.height) * 0.14).clamp(8.0, 18.0);
    final xLeft = Offset(rect.left, yMid);
    final xRight = Offset(rect.right, yMid);
    final yBottom = Offset(xMid, rect.bottom);
    final yTop = Offset(xMid, rect.top);
    canvas
      ..drawLine(xLeft, xRight, paint)
      ..drawLine(xRight, xRight + Offset(-head, -head * 0.55), paint)
      ..drawLine(xRight, xRight + Offset(-head, head * 0.55), paint)
      ..drawLine(yBottom, yTop, paint)
      ..drawLine(yTop, yTop + Offset(-head * 0.55, head), paint)
      ..drawLine(yTop, yTop + Offset(head * 0.55, head), paint);
  }

  void _drawLeftBrace(Canvas canvas, Rect rect, Paint paint) {
    final midX = rect.center.dx;
    final midY = rect.center.dy;
    final r = (rect.height * 0.1).clamp(4.0, 18.0);
    final path = Path()
      ..moveTo(rect.right, rect.top)
      ..lineTo(midX + r * 0.2, rect.top)
      ..lineTo(midX, rect.top + r)
      ..lineTo(midX, midY - r)
      ..lineTo(rect.left, midY)
      ..lineTo(midX, midY + r)
      ..lineTo(midX, rect.bottom - r)
      ..lineTo(midX + r * 0.2, rect.bottom)
      ..lineTo(rect.right, rect.bottom);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ShapePreviewPainter oldDelegate) =>
      oldDelegate.preview.preset != preview.preset ||
      oldDelegate.preview.start != preview.start ||
      oldDelegate.preview.end != preview.end ||
      oldDelegate.preview.color != preview.color ||
      oldDelegate.preview.strokeWidth != preview.strokeWidth;
}
