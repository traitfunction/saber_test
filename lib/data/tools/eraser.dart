import 'dart:math';
import 'dart:ui';

import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:sbn/tool_id.dart';

double square(double x) => x * x;
double sqrDistanceBetween(Offset p1, Offset p2) =>
    square(p1.dx - p2.dx) + square(p1.dy - p2.dy);

/// Squared distance from point [p] to line segment `[a, b]`.
double sqrDistanceToSegment(Offset p, Offset a, Offset b) {
  final abx = b.dx - a.dx;
  final aby = b.dy - a.dy;
  final abLenSq = abx * abx + aby * aby;
  if (abLenSq <= 1e-6) return sqrDistanceBetween(p, a);
  final t = (((p.dx - a.dx) * abx) + ((p.dy - a.dy) * aby)) / abLenSq;
  final clamped = t.clamp(0.0, 1.0);
  final proj = Offset(a.dx + abx * clamped, a.dy + aby * clamped);
  return sqrDistanceBetween(p, proj);
}

/// Computes a Noteshelf-style velocity-scaled eraser radius.
///
/// Slow erasing (`<= 250 px/s`) stays at [baseSize] for precision;
/// fast sweeping scales smoothly up to `min(baseSize * maxScale, maxSize)`.
double computeDynamicEraserSize({
  required double baseSize,
  required double speedPxPerSec,
  required bool enabled,
  double maxScale = 3.0,
  double maxSize = 90.0,
}) {
  if (!enabled || speedPxPerSec <= 250.0) return baseSize;
  const maxSpeed = 2400.0;
  final normalized = ((speedPxPerSec - 250.0) / (maxSpeed - 250.0)).clamp(
    0.0,
    1.0,
  );
  final factor = 1.0 + normalized * (maxScale - 1.0);
  final scaled = baseSize * factor;
  return scaled.clamp(baseSize, maxSize < baseSize ? baseSize : maxSize);
}

class Eraser extends Tool {
  final double size;
  late final double sqrSize = square(size);

  List<Stroke> _erased = [];
  List<Stroke> _partialRemoved = [];
  List<Stroke> _partialAdded = [];
  final Set<Stroke> _originalRemovedSet = {};

  new({double? size}) : size = size ?? stows.eraserSize.value;

  @override
  ToolId get toolId => .eraser;

  /// Returns any [strokes] that are close to the given [eraserPos].
  List<Stroke> checkForOverlappingStrokes(
    Offset eraserPos,
    List<Stroke> strokes, {
    double? overrideSize,
  }) {
    final activeSqrSize = overrideSize != null ? square(overrideSize) : sqrSize;
    final List<Stroke> overlapping = [];
    for (int i = 0; i < strokes.length; i++) {
      final stroke = strokes[i];
      if (_shouldStrokeBeErased(eraserPos, stroke, activeSqrSize)) {
        overlapping.add(stroke);
        _erased.add(stroke);
      }
    }
    return overlapping;
  }

  /// Partially erases only the segments of [strokes] intersecting the circle
  /// centered at [eraserPos] with radius [overrideSize] (or [size]).
  ///
  /// Returns the strokes removed and newly created replacement sub-strokes.
  /// Geometric shape strokes ([CircleStroke]/[RectangleStroke]) are deleted whole.
  ({List<Stroke> removed, List<Stroke> added}) splitStrokesPartially(
    Offset eraserPos,
    List<Stroke> strokes, {
    double? overrideSize,
  }) {
    final activeSize = overrideSize ?? size;
    final activeSqrSize = square(activeSize);
    final removed = <Stroke>[];
    final added = <Stroke>[];

    for (final stroke in strokes) {
      if (stroke.isEmpty) continue;
      final isShape = stroke is CircleStroke || stroke is RectangleStroke;
      if (isShape) {
        if (_shouldStrokeBeErased(eraserPos, stroke, activeSqrSize)) {
          removed.add(stroke);
        }
        continue;
      }

      // Check centerline segments against eraser radius (+ slight stroke width allowance).
      final effectiveRadius = activeSize + (stroke.options.size * 0.35);
      final effectiveSqr = square(effectiveRadius);

      final pts = stroke.rawPoints;
      if (pts.length == 1) {
        final p0 = Offset(pts[0].dx, pts[0].dy);
        if (sqrDistanceBetween(eraserPos, p0) <= effectiveSqr) {
          removed.add(stroke);
        }
        continue;
      }

      // Mark points inside the eraser circle and also detect segments crossing it.
      final keep = List<bool>.filled(pts.length, true);
      var hitAny = false;
      for (int i = 0; i < pts.length; i++) {
        final pi = Offset(pts[i].dx, pts[i].dy);
        if (sqrDistanceBetween(eraserPos, pi) <= effectiveSqr) {
          keep[i] = false;
          hitAny = true;
        }
      }
      final splitAfter = List<bool>.filled(pts.length, false);
      for (int i = 0; i < pts.length - 1; i++) {
        if (!keep[i] || !keep[i + 1]) continue;
        final a = Offset(pts[i].dx, pts[i].dy);
        final b = Offset(pts[i + 1].dx, pts[i + 1].dy);
        if (sqrDistanceToSegment(eraserPos, a, b) <= effectiveSqr) {
          splitAfter[i] = true;
          hitAny = true;
        }
      }

      if (!hitAny) continue;
      removed.add(stroke);

      final segments = <List<PointVector>>[];
      var current = <PointVector>[];
      for (int i = 0; i < pts.length; i++) {
        if (keep[i]) {
          current.add(pts[i]);
          if (splitAfter[i] && current.isNotEmpty) {
            segments.add(current);
            current = <PointVector>[];
          }
        } else if (current.isNotEmpty) {
          segments.add(current);
          current = <PointVector>[];
        }
      }
      if (current.isNotEmpty) segments.add(current);

      for (final seg in segments) {
        if (seg.isEmpty) continue;
        final sub = Stroke(
          color: stroke.color,
          pressureEnabled: stroke.pressureEnabled,
          options: stroke.options.copyWith(isComplete: true),
          pageIndex: stroke.pageIndex,
          page: stroke.page,
          toolId: stroke.toolId,
        );
        sub.setRawPoints(
          seg.length == 1 ? [seg.first, seg.first] : seg,
        );
        added.add(sub);
      }
    }

    // Track cumulative atomic undo diff across the entire drag gesture.
    for (final s in removed) {
      if (_partialAdded.contains(s)) {
        _partialAdded.remove(s);
      } else if (_originalRemovedSet.add(s)) {
        _partialRemoved.add(s);
      }
    }
    _partialAdded.addAll(added);

    return (removed: removed, added: added);
  }

  /// Returns the strokes that have been erased during this drag (whole-stroke mode).
  List<Stroke> onDragEnd() {
    final List<Stroke> erased = _erased;
    _erased = [];
    return erased;
  }

  /// Returns the atomic `(removed, added)` diff accumulated during a partial-erase drag.
  ({List<Stroke> removed, List<Stroke> added}) onPartialDragEnd() {
    final result = (
      removed: List<Stroke>.from(_partialRemoved),
      added: List<Stroke>.from(_partialAdded),
    );
    _partialRemoved = [];
    _partialAdded = [];
    _originalRemovedSet.clear();
    return result;
  }

  static bool _shouldStrokeBeErased(
    Offset eraserPos,
    Stroke stroke,
    double sqrSize,
  ) {
    final radius = sqrt(sqrSize);

    // O(1) analytical hit-test for geometric CircleStroke & RectangleStroke
    // (avoids allocating polygons and catches edges accurately even on large shapes).
    if (stroke is CircleStroke) {
      final hitTol = radius + stroke.options.size * 0.5;
      final distToCenter = (eraserPos - stroke.center).distance;
      return (distToCenter - stroke.radius).abs() <= hitTol;
    }
    if (stroke is RectangleStroke) {
      final r = stroke.rect;
      final hitTol = radius + stroke.options.size * 0.5;
      final hitTolSq = hitTol * hitTol;
      // Fast AABB reject.
      if (eraserPos.dx < r.left - hitTol ||
          eraserPos.dx > r.right + hitTol ||
          eraserPos.dy < r.top - hitTol ||
          eraserPos.dy > r.bottom + hitTol) {
        return false;
      }
      return sqrDistanceToSegment(eraserPos, r.topLeft, r.topRight) <= hitTolSq ||
          sqrDistanceToSegment(eraserPos, r.topRight, r.bottomRight) <= hitTolSq ||
          sqrDistanceToSegment(eraserPos, r.bottomRight, r.bottomLeft) <= hitTolSq ||
          sqrDistanceToSegment(eraserPos, r.bottomLeft, r.topLeft) <= hitTolSq;
    }

    if (stroke.length <= 3) {
      if (stroke.lowQualityPath.contains(eraserPos)) return true;
    }

    // Fast centerline segment test for normal/shape polyline strokes (avoids
    // calling perfect_freehand `lowQualityPolygon` during sweeping erase).
    final pts = stroke.rawPoints;
    if (pts.length >= 2) {
      final hitTolSq = square(radius + stroke.options.size * 0.45);
      final step = pts.length > 180 ? 2 : 1;
      for (int i = 0; i < pts.length - 1; i += step) {
        final next = min(pts.length - 1, i + step);
        if (sqrDistanceToSegment(
              eraserPos,
              Offset(pts[i].dx, pts[i].dy),
              Offset(pts[next].dx, pts[next].dy),
            ) <=
            hitTolSq) {
          return true;
        }
      }
      return false;
    }

    /// skip checking every few vertices for performance
    final int verticesToSkip = switch (stroke.lowQualityPolygon.length) {
      < 100 => 0,
      < 1000 => 1,
      _ => 2,
    };

    for (
      int i = 0;
      i < stroke.lowQualityPolygon.length;
      i += verticesToSkip + 1
    ) {
      final Offset strokeVertex = stroke.lowQualityPolygon[i];
      if (sqrDistanceBetween(strokeVertex, eraserPos) <= sqrSize) return true;
    }
    return false;
  }
}
