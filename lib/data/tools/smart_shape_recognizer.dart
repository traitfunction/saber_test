import 'dart:convert';
import 'dart:math';

import 'package:flutter/painting.dart';

class CloudPoint {
  const new(this.x, this.y, this.strokeId);

  final double x;
  final double y;
  final int strokeId;

  Map<String, dynamic> toJson() => {'x': x, 'y': y, 's': strokeId};

  static CloudPoint fromJson(Map<String, dynamic> json) => CloudPoint(
    (json['x'] as num).toDouble(),
    (json['y'] as num).toDouble(),
    (json['s'] as num?)?.toInt() ?? 0,
  );
}

/// A user-recorded shape template (one or more strokes) normalized for
/// stroke-order-invariant `$P` point-cloud matching.
class CustomShapeTemplate {
  const new({
    required this.id,
    required this.name,
    required this.cloud,
    required this.canonicalStrokes,
    this.sampleCount = 1,
  });

  final String id;
  final String name;
  final List<CloudPoint> cloud;

  /// Canonical strokes normalized into `[0, 1]` bounding coordinates so the
  /// matched template can be stamped back crisply into the user's drawn box.
  final List<List<Offset>> canonicalStrokes;
  final int sampleCount;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'n': sampleCount,
    'cloud': [for (final p in cloud) p.toJson()],
    'strokes': [
      for (final s in canonicalStrokes)
        [
          for (final pt in s) [pt.dx, pt.dy],
        ],
    ],
  };

  static CustomShapeTemplate? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final id = raw['id'] as String?;
    final name = raw['name'] as String?;
    final rawCloud = raw['cloud'];
    final rawStrokes = raw['strokes'];
    if (id == null || name == null || rawCloud is! List || rawStrokes is! List) {
      return null;
    }
    try {
      final cloud = [
        for (final p in rawCloud)
          if (p is Map) CloudPoint.fromJson(p.cast<String, dynamic>()),
      ];
      final strokes = <List<Offset>>[];
      for (final s in rawStrokes) {
        if (s is! List) continue;
        final pts = <Offset>[];
        for (final pt in s) {
          if (pt is List && pt.length >= 2) {
            pts.add(
              Offset((pt[0] as num).toDouble(), (pt[1] as num).toDouble()),
            );
          }
        }
        if (pts.isNotEmpty) strokes.add(pts);
      }
      if (cloud.isEmpty || strokes.isEmpty) return null;
      return CustomShapeTemplate(
        id: id,
        name: name,
        cloud: cloud,
        canonicalStrokes: strokes,
        sampleCount: (raw['n'] as num?)?.toInt() ?? 1,
      );
    } catch (_) {
      return null;
    }
  }
}

enum SmartShapeKind {
  line,
  rectangle,
  diamond,
  circle,
  oval,
  triangle,
  rightTriangle,
  quad,
  customTemplate,
}

class SmartShapeMatch {
  const new({
    required this.kind,
    required this.points,
    this.bounds,
    this.circleCenter,
    this.circleRadius,
    this.templateName,
    this.score = 1.0,
    this.allStrokes = const [],
  });

  final SmartShapeKind kind;

  /// Canonical points for single-stroke output (or primary stroke).
  final List<Offset> points;

  /// Bounding rect for [SmartShapeKind.rectangle] / [SmartShapeKind.oval].
  final Rect? bounds;

  /// Circle params for [SmartShapeKind.circle].
  final Offset? circleCenter;
  final double? circleRadius;

  /// Matched user template name when [kind] == [SmartShapeKind.customTemplate].
  final String? templateName;

  /// Normalized confidence score (`0..1`, higher is better).
  final double score;

  /// All fitted strokes for multi-stroke custom templates.
  final List<List<Offset>> allStrokes;
}

/// Zero-dependency hybrid shape recognizer combining:
/// - **A**: Geometric feature recognition (line, rectangle, diamond, circle,
///   oval, triangle, right triangle, quad via RDP corner simplification +
///   aspect/circularity/angle invariants).
/// - **B**: User-trainable `$P` point-cloud template matcher supporting both
///   single-stroke and multi-stroke personal symbols (order- and direction-
///   invariant).
abstract final class SmartShapeRecognizer {
  static const int cloudSize = 40;

  static List<CustomShapeTemplate> decodeTemplates(String rawJson) {
    if (rawJson.trim().isEmpty) return <CustomShapeTemplate>[];
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! List) return <CustomShapeTemplate>[];
      return decoded
          .map(CustomShapeTemplate.fromJson)
          .whereType<CustomShapeTemplate>()
          .toList();
    } catch (_) {
      return <CustomShapeTemplate>[];
    }
  }

  static String encodeTemplates(List<CustomShapeTemplate> templates) =>
      jsonEncode([for (final t in templates) t.toJson()]);

  /// Builds a normalized personal template from 1+ raw user strokes.
  static CustomShapeTemplate? buildTemplate({
    required String id,
    required String name,
    required List<List<Offset>> rawStrokes,
  }) {
    final cleaned = [
      for (final s in rawStrokes)
        if (s.length >= 2) s,
    ];
    if (cleaned.isEmpty) return null;

    final cloud = normalizeToCloud(cleaned, n: cloudSize);
    if (cloud.isEmpty) return null;

    final rect = _boundsOfAll(cleaned);
    final w = max(1.0, rect.width);
    final h = max(1.0, rect.height);
    final canonical = [
      for (final s in cleaned)
        [
          for (final pt in s)
            Offset((pt.dx - rect.left) / w, (pt.dy - rect.top) / h),
        ],
    ];

    return CustomShapeTemplate(
      id: id,
      name: name.trim(),
      cloud: cloud,
      canonicalStrokes: canonical,
    );
  }

  /// Main entry point: matches user strokes against personal templates first
  /// (exact stroke-count + tight threshold so loose scribbles never misfire),
  /// then falls back to geometric feature recognition.
  static SmartShapeMatch? recognize(
    List<List<Offset>> rawStrokes, {
    List<CustomShapeTemplate> customTemplates = const [],
    double customMatchThreshold = 0.135,
  }) {
    final cleaned = [
      for (final s in rawStrokes)
        if (s.length >= 2) s,
    ];
    if (cleaned.isEmpty) return null;

    // 1) Try user-recorded personal `$P` templates (require same stroke count
    //    and tight threshold so simple strokes never falsely snap to stars/X).
    if (customTemplates.isNotEmpty) {
      final candidate = normalizeToCloud(cleaned, n: cloudSize);
      CustomShapeTemplate? best;
      double bestDist = double.infinity;
      for (final tpl in customTemplates) {
        if (tpl.canonicalStrokes.length != cleaned.length) continue;
        final d = cloudDistance(candidate, tpl.cloud);
        if (d < bestDist) {
          bestDist = d;
          best = tpl;
        }
      }
      if (best != null && bestDist <= customMatchThreshold) {
        final rect = _boundsOfAll(cleaned);
        final tplBounds = _boundsOfAll(best.canonicalStrokes);
        final tw = max(1e-4, tplBounds.width);
        final th = max(1e-4, tplBounds.height);
        // Preserve the template's original aspect ratio centered inside the
        // user's drawn box so ticks/integrals/stars never look squashed.
        final scale = min(
          max(1.0, rect.width) / tw,
          max(1.0, rect.height) / th,
        );
        final drawW = tw * scale;
        final drawH = th * scale;
        final offsetX = rect.center.dx - drawW / 2;
        final offsetY = rect.center.dy - drawH / 2;

        final fitted = [
          for (final s in best.canonicalStrokes)
            _densifyPolyline([
              for (final p in s)
                Offset(
                  offsetX + ((p.dx - tplBounds.left) / tw) * drawW,
                  offsetY + ((p.dy - tplBounds.top) / th) * drawH,
                ),
            ]),
        ];
        final score = (1.0 - bestDist / 0.5).clamp(0.0, 1.0);
        return SmartShapeMatch(
          kind: SmartShapeKind.customTemplate,
          points: fitted.first,
          allStrokes: fitted,
          bounds: rect,
          templateName: best.name,
          score: score,
        );
      }
    }

    // 2) Single-stroke geometric feature recognition.
    if (cleaned.length == 1) {
      return _recognizeSingleGeometric(cleaned.first);
    }

    return null;
  }

  /// Inserts light intermediate points along straight segments so sharp corners
  /// stay crisp when rendered by `perfect_freehand`.
  static List<Offset> _densifyPolyline(List<Offset> pts) {
    if (pts.length < 2) return pts;
    final out = <Offset>[pts.first];
    for (int i = 0; i < pts.length - 1; i++) {
      final a = pts[i];
      final b = pts[i + 1];
      final len = (b - a).distance;
      final steps = (len / 12.0).ceil().clamp(1, 10);
      for (int k = 1; k <= steps; k++) {
        out.add(Offset.lerp(a, b, k / steps)!);
      }
    }
    return out;
  }

  static SmartShapeMatch? _recognizeSingleGeometric(List<Offset> pts) {
    if (pts.length < 2) return null;
    final rect = _boundsOf(pts);
    final diag = sqrt(rect.width * rect.width + rect.height * rect.height);
    if (diag < 12) return null;

    final pathLen = _pathLength(pts);
    if (pathLen < 12) return null;

    final endDist = (pts.last - pts.first).distance;

    // A) Straight line check.
    if (endDist / pathLen > 0.90) {
      return SmartShapeMatch(
        kind: SmartShapeKind.line,
        points: _sampleLine(pts.first, pts.last, 10),
        bounds: rect,
        score: (endDist / pathLen).clamp(0.0, 1.0),
      );
    }

    // B) Closed shape checks.
    final isClosed = endDist <= diag * 0.24 || endDist <= pathLen * 0.14;
    if (!isClosed) return null;

    // Simplify with Douglas-Peucker to detect crisp corner count.
    final closedPts = [...pts, pts.first];
    final simplified = _rdp(closedPts, max(3.5, diag * 0.068));
    // Drop trailing duplicate close point.
    final corners = simplified.length > 1
        ? simplified.sublist(0, simplified.length - 1)
        : simplified;

    // Circularity / ellipse fit test.
    final cx = rect.center.dx;
    final cy = rect.center.dy;
    final rx = max(1.0, rect.width / 2);
    final ry = max(1.0, rect.height / 2);
    final ellipseErr = _ellipseNormalizedError(pts, cx, cy, rx, ry);
    final aspect = max(rx, ry) / max(1.0, min(rx, ry));

    // Check 3 corners -> triangle or right triangle.
    if (corners.length == 3) {
      final hasRightAngle = _hasRightAngle(corners, toleranceDeg: 16);
      final a = corners[0], b = corners[1], c = corners[2];
      final poly = [
        ..._sampleLine(a, b, 8),
        ..._sampleLine(b, c, 8).skip(1),
        ..._sampleLine(c, a, 8).skip(1),
      ];
      return SmartShapeMatch(
        kind: hasRightAngle
            ? SmartShapeKind.rightTriangle
            : SmartShapeKind.triangle,
        points: poly,
        bounds: rect,
        score: 0.92,
      );
    }

    // Check 4 corners -> rectangle, diamond, or general quad.
    if (corners.length == 4 && ellipseErr > 0.095) {
      if (_isDiamond(corners, rect)) {
        final t = Offset(rect.center.dx, rect.top);
        final r = Offset(rect.right, rect.center.dy);
        final b = Offset(rect.center.dx, rect.bottom);
        final l = Offset(rect.left, rect.center.dy);
        return SmartShapeMatch(
          kind: SmartShapeKind.diamond,
          points: [
            ..._sampleLine(t, r, 6),
            ..._sampleLine(r, b, 6).skip(1),
            ..._sampleLine(b, l, 6).skip(1),
            ..._sampleLine(l, t, 6).skip(1),
          ],
          bounds: rect,
          score: 0.9,
        );
      }
      if (_isAxisAlignedRect(corners, rect)) {
        return SmartShapeMatch(
          kind: SmartShapeKind.rectangle,
          points: [
            rect.topLeft,
            rect.topRight,
            rect.bottomRight,
            rect.bottomLeft,
            rect.topLeft,
          ],
          bounds: rect,
          score: 0.95,
        );
      }
      final a = corners[0], b = corners[1], c = corners[2], d = corners[3];
      return SmartShapeMatch(
        kind: SmartShapeKind.quad,
        points: [
          ..._sampleLine(a, b, 6),
          ..._sampleLine(b, c, 6).skip(1),
          ..._sampleLine(c, d, 6).skip(1),
          ..._sampleLine(d, a, 6).skip(1),
        ],
        bounds: rect,
        score: 0.82,
      );
    }

    // Smooth closed loop -> circle or oval.
    if (ellipseErr <= 0.17) {
      if (aspect <= 1.28) {
        final r = (rx + ry) / 2;
        return SmartShapeMatch(
          kind: SmartShapeKind.circle,
          points: [
            for (int i = 0; i <= 36; i++)
              Offset(
                cx + r * cos(i / 36 * 2 * pi),
                cy + r * sin(i / 36 * 2 * pi),
              ),
          ],
          bounds: Rect.fromCircle(center: Offset(cx, cy), radius: r),
          circleCenter: Offset(cx, cy),
          circleRadius: r,
          score: (1.0 - ellipseErr).clamp(0.0, 1.0),
        );
      }
      return SmartShapeMatch(
        kind: SmartShapeKind.oval,
        points: [
          for (int i = 0; i <= 48; i++)
            Offset(
              cx + rx * cos(i / 48 * 2 * pi),
              cy + ry * sin(i / 48 * 2 * pi),
            ),
        ],
        bounds: rect,
        score: (1.0 - ellipseErr).clamp(0.0, 1.0),
      );
    }

    return null;
  }

  /// Normalizes 1+ strokes into an aspect-preserving, centered `$P` point cloud.
  static List<CloudPoint> normalizeToCloud(
    List<List<Offset>> strokes, {
    int n = cloudSize,
  }) {
    final flat = <CloudPoint>[];
    for (int sid = 0; sid < strokes.length; sid++) {
      for (final p in strokes[sid]) {
        flat.add(CloudPoint(p.dx, p.dy, sid));
      }
    }
    if (flat.isEmpty) return const [];

    final resampled = _resampleCloud(flat, n);
    double minX = double.infinity, minY = double.infinity;
    double maxX = -double.infinity, maxY = -double.infinity;
    for (final p in resampled) {
      minX = min(minX, p.x);
      minY = min(minY, p.y);
      maxX = max(maxX, p.x);
      maxY = max(maxY, p.y);
    }
    final size = max(1e-6, max(maxX - minX, maxY - minY));

    double cx = 0, cy = 0;
    final scaled = <CloudPoint>[];
    for (final p in resampled) {
      final sx = (p.x - minX) / size;
      final sy = (p.y - minY) / size;
      cx += sx;
      cy += sy;
      scaled.add(CloudPoint(sx, sy, p.strokeId));
    }
    cx /= scaled.length;
    cy /= scaled.length;

    return [for (final p in scaled) CloudPoint(p.x - cx, p.y - cy, p.strokeId)];
  }

  /// Symmetric `$P` greedy cloud distance (lower = more similar).
  static double cloudDistance(List<CloudPoint> a, List<CloudPoint> b) {
    if (a.isEmpty || b.isEmpty) return double.infinity;
    return min(_greedyCloudMatch(a, b), _greedyCloudMatch(b, a));
  }

  static double _greedyCloudMatch(List<CloudPoint> a, List<CloudPoint> b) {
    final n = a.length;
    final used = List<bool>.filled(b.length, false);
    double sum = 0;
    for (int i = 0; i < n; i++) {
      double minD = double.infinity;
      int bestIdx = -1;
      for (int j = 0; j < b.length; j++) {
        if (used[j]) continue;
        final dx = a[i].x - b[j].x;
        final dy = a[i].y - b[j].y;
        final d = sqrt(dx * dx + dy * dy);
        if (d < minD) {
          minD = d;
          bestIdx = j;
        }
      }
      if (bestIdx != -1) {
        used[bestIdx] = true;
        sum += minD;
      }
    }
    return sum / n;
  }

  static List<CloudPoint> _resampleCloud(List<CloudPoint> pts, int n) {
    double totalLen = 0;
    for (int i = 1; i < pts.length; i++) {
      if (pts[i].strokeId == pts[i - 1].strokeId) {
        totalLen += _dist(pts[i - 1], pts[i]);
      }
    }
    if (totalLen <= 1e-6) {
      return List.filled(n, pts.first);
    }

    final interval = totalLen / (n - 1);
    double D = 0;
    final src = List<CloudPoint>.from(pts);
    final out = <CloudPoint>[src.first];
    int i = 1;
    while (i < src.length) {
      if (src[i].strokeId == src[i - 1].strokeId) {
        final d = _dist(src[i - 1], src[i]);
        if (d > 1e-6 && D + d >= interval) {
          final t = (interval - D) / d;
          final q = CloudPoint(
            src[i - 1].x + t * (src[i].x - src[i - 1].x),
            src[i - 1].y + t * (src[i].y - src[i - 1].y),
            src[i].strokeId,
          );
          out.add(q);
          src.insert(i, q);
          D = 0;
        } else {
          D += d;
        }
      }
      i++;
    }
    while (out.length < n) {
      out.add(src.last);
    }
    return out.length > n ? out.sublist(0, n) : out;
  }

  static double _dist(CloudPoint a, CloudPoint b) {
    final dx = a.x - b.x;
    final dy = a.y - b.y;
    return sqrt(dx * dx + dy * dy);
  }

  static Rect _boundsOf(List<Offset> pts) {
    double minX = double.infinity, minY = double.infinity;
    double maxX = -double.infinity, maxY = -double.infinity;
    for (final p in pts) {
      if (p.dx < minX) minX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy > maxY) maxY = p.dy;
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  static Rect _boundsOfAll(List<List<Offset>> strokes) {
    double minX = double.infinity, minY = double.infinity;
    double maxX = -double.infinity, maxY = -double.infinity;
    for (final s in strokes) {
      for (final p in s) {
        if (p.dx < minX) minX = p.dx;
        if (p.dy < minY) minY = p.dy;
        if (p.dx > maxX) maxX = p.dx;
        if (p.dy > maxY) maxY = p.dy;
      }
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  static double _pathLength(List<Offset> pts) {
    double total = 0;
    for (int i = 1; i < pts.length; i++) {
      total += (pts[i] - pts[i - 1]).distance;
    }
    return total;
  }

  static double _ellipseNormalizedError(
    List<Offset> pts,
    double cx,
    double cy,
    double rx,
    double ry,
  ) {
    double errSum = 0;
    for (final p in pts) {
      final nx = (p.dx - cx) / rx;
      final ny = (p.dy - cy) / ry;
      final r = sqrt(nx * nx + ny * ny);
      errSum += (r - 1.0).abs();
    }
    return errSum / pts.length;
  }

  static List<Offset> _rdp(List<Offset> pts, double epsilon) {
    if (pts.length < 3) return pts;
    double maxDist = 0;
    int index = 0;
    final a = pts.first;
    final b = pts.last;
    for (int i = 1; i < pts.length - 1; i++) {
      final d = _perpDist(pts[i], a, b);
      if (d > maxDist) {
        maxDist = d;
        index = i;
      }
    }
    if (maxDist > epsilon) {
      final left = _rdp(pts.sublist(0, index + 1), epsilon);
      final right = _rdp(pts.sublist(index), epsilon);
      return [...left.sublist(0, left.length - 1), ...right];
    }
    return [a, b];
  }

  static double _perpDist(Offset p, Offset a, Offset b) {
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final lenSq = dx * dx + dy * dy;
    if (lenSq < 1e-6) return (p - a).distance;
    final num = ((b.dy - a.dy) * p.dx - (b.dx - a.dx) * p.dy + b.dx * a.dy - b.dy * a.dx).abs();
    return num / sqrt(lenSq);
  }

  static bool _hasRightAngle(List<Offset> tri, {double toleranceDeg = 16}) {
    for (int i = 0; i < 3; i++) {
      final p = tri[i];
      final v1 = tri[(i + 1) % 3] - p;
      final v2 = tri[(i + 2) % 3] - p;
      final denom = v1.distance * v2.distance;
      if (denom < 1e-6) continue;
      final cosA = ((v1.dx * v2.dx + v1.dy * v2.dy) / denom).clamp(-1.0, 1.0);
      final deg = acos(cosA) * 180 / pi;
      if ((deg - 90).abs() <= toleranceDeg) return true;
    }
    return false;
  }

  static bool _isAxisAlignedRect(List<Offset> corners, Rect rect) {
    final tolX = rect.width * 0.18;
    final tolY = rect.height * 0.18;
    int aligned = 0;
    for (final c in corners) {
      final nearEdgeX = (c.dx - rect.left).abs() <= tolX ||
          (c.dx - rect.right).abs() <= tolX;
      final nearEdgeY = (c.dy - rect.top).abs() <= tolY ||
          (c.dy - rect.bottom).abs() <= tolY;
      if (nearEdgeX && nearEdgeY) aligned++;
    }
    return aligned >= 4;
  }

  static bool _isDiamond(List<Offset> corners, Rect rect) {
    final midTargets = [
      Offset(rect.center.dx, rect.top),
      Offset(rect.right, rect.center.dy),
      Offset(rect.center.dx, rect.bottom),
      Offset(rect.left, rect.center.dy),
    ];
    final tol = max(rect.width, rect.height) * 0.22;
    int matched = 0;
    for (final target in midTargets) {
      if (corners.any((c) => (c - target).distance <= tol)) matched++;
    }
    return matched >= 4;
  }

  static List<Offset> _sampleLine(Offset a, Offset b, int steps) => [
    for (int i = 0; i <= steps; i++) Offset.lerp(a, b, i / steps)!,
  ];
}
