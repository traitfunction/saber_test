import 'dart:async';
import 'dart:math';

import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:one_dollar_unistroke_recognizer/one_dollar_unistroke_recognizer.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/smart_shape_recognizer.dart';
import 'package:saber/i18n/strings.g.dart';

/// Preset geometric shapes drawable directly by dragging on the canvas.
enum PresetShape {
  freeform('自由识别', Icons.auto_awesome),
  line('直线', Icons.horizontal_rule),
  arrow('箭头', Icons.north_east),
  doubleArrow('双向箭头', Icons.open_in_full),
  rectangle('矩形', Icons.crop_square),
  circle('圆形', Icons.circle_outlined),
  oval('椭圆', Icons.panorama_fish_eye),
  triangle('三角形', Icons.change_history),
  rightTriangle('直角三角', Icons.signal_cellular_null),
  diamond('菱形', Icons.diamond_outlined),
  coordinate('坐标系', Icons.add_chart),
  brace('大括号 { }', Icons.data_object);

  new(this.label, this.icon);
  final String label;
  final IconData icon;
}

class ShapePen extends Pen {
  new()
    : super(
        name: t.editor.pens.shapePen,
        sizeMin: 1,
        sizeMax: 25,
        sizeStep: 1,
        icon: shapePenIcon,
        options: stows.lastShapePenOptions.value,
        pressureEnabled: false,
        color: Color(stows.lastShapePenColor.value),
        toolId: .shapePen,
      );

  static late ShapePen _currentShapePen = ShapePen();
  static ShapePen get currentShapePen => _currentShapePen;
  static set currentShapePen(ShapePen pen) => _currentShapePen = pen;

  static PresetShape activePreset = PresetShape.rectangle;

  /// When non-null, dragging directly stamps this imported/custom shape
  /// template as a fixed preset (just like arrow/rectangle/circle) instead of
  /// requiring freeform recognition.
  static CustomShapeTemplate? activeCustomTemplate;

  /// Context-sensitive shape parameters (shown only for relevant shapes).
  static var dashed = false;
  static var angleSnap = true;
  static var arrowHeadScale = 1.0; // 0.7 small, 1.0 medium, 1.45 large
  static var rectCornerRadius = 0.0; // 0 sharp, 12 soft, 26 pill
  static var shapeCenterGuide = false; // center cross preview for circle/oval
  static var firstQuadrantAxes = false;
  static var axisTicks = false;
  static var axisTickCount = 5;
  /// 0 = loose (0.17), 1 = balanced (0.135), 2 = strict (0.095).
  static var recognitionStrictness = 1;

  /// Extra strokes produced when matching multi-stroke custom templates,
  /// dashed outlines, or axis ticks.
  static final List<Stroke> pendingExtraStrokes = [];

  /// Short human-readable label of the most recent smart recognition result.
  static String? lastRecognizedLabel;

  static final log = Logger('ShapePen');
  static const shapePenIcon = FontAwesomeIcons.shapes;

  static RecognizedUnistroke? detectedShape;
  void _detectShape() {
    detectedShape = Pen.currentStroke?.detectShape();
  }

  static Timer? _detectShapeDebouncer;
  static var debounceDuration = getDebounceFromPref();
  static Duration getDebounceFromPref() {
    assert(stows.shapeRecognitionDelay.loaded);
    final ms = stows.shapeRecognitionDelay.value;
    if (ms < 0) {
      return const Duration(hours: 1);
    } else {
      return Duration(milliseconds: ms);
    }
  }

  /// Snaps [end] relative to [start] onto multiples of 45° when within ±6°.
  static Offset snapEndpoint(
    Offset start,
    Offset end, {
    required PresetShape preset,
    required bool enabled,
  }) {
    if (!enabled) return end;
    if (preset != PresetShape.line &&
        preset != PresetShape.arrow &&
        preset != PresetShape.doubleArrow) {
      return end;
    }
    final delta = end - start;
    final len = delta.distance;
    if (len < 10) return end;
    final angle = atan2(delta.dy, delta.dx);
    const step = pi / 4;
    final nearest = (angle / step).round() * step;
    if ((angle - nearest).abs() <= 6 * pi / 180) {
      return start + Offset(cos(nearest), sin(nearest)) * len;
    }
    return end;
  }

  Offset? _dragStart;
  Offset? _dragEnd;
  EditorPage? _dragPage;
  int _dragPageIndex = 0;

  @override
  void onDragStart(
    Offset position,
    EditorPage page,
    int pageIndex,
    double? pressure,
  ) {
    _dragStart = position;
    _dragEnd = position;
    _dragPage = page;
    _dragPageIndex = pageIndex;
    if (activeCustomTemplate == null && activePreset == PresetShape.freeform) {
      super.onDragStart(position, page, pageIndex, pressure);
      return;
    }
    // Keep Pen.currentStroke null during preset/template drag; ShapePreviewOverlay
    // renders the live 120fps native GPU preview directly until pen-up.
    Pen.currentStroke = null;
  }

  @override
  void onDragUpdate(Offset position, double? pressure) {
    if (activeCustomTemplate == null && activePreset == PresetShape.freeform) {
      super.onDragUpdate(position, pressure);
      final isPreviewEnabled = debounceDuration < const Duration(hours: 1);
      final isTimerActive = _detectShapeDebouncer?.isActive ?? false;
      if (isPreviewEnabled && !isTimerActive) {
        _detectShapeDebouncer = Timer(debounceDuration, _detectShape);
      }
      return;
    }
    _dragEnd = position;
  }

  @override
  Stroke? onDragEnd() {
    pendingExtraStrokes.clear();
    lastRecognizedLabel = null;

    if (activeCustomTemplate != null) {
      final tpl = activeCustomTemplate!;
      final start = _dragStart;
      final rawEnd = _dragEnd;
      _dragStart = null;
      _dragEnd = null;
      Pen.currentStroke = null;
      if (start == null || rawEnd == null || (rawEnd - start).distance < 6) {
        return null;
      }
      final built = _buildCustomTemplateStrokes(tpl, start, rawEnd);
      if (built.isEmpty) return null;
      if (built.length > 1) {
        pendingExtraStrokes.addAll(built.skip(1));
      }
      return built.first
        ..options.isComplete = true
        ..markPolygonNeedsUpdating();
    }

    if (activePreset != PresetShape.freeform) {
      final start = _dragStart;
      final rawEnd = _dragEnd;
      _dragStart = null;
      _dragEnd = null;
      Pen.currentStroke = null;
      if (start == null || rawEnd == null || (rawEnd - start).distance < 4) {
        return null;
      }
      final end = snapEndpoint(
        start,
        rawEnd,
        preset: activePreset,
        enabled: angleSnap,
      );
      final built = _buildPresetStrokes(start, end);
      if (built.isEmpty) return null;
      if (built.length > 1) {
        pendingExtraStrokes.addAll(built.skip(1));
      }
      return built.first
        ..options.isComplete = true
        ..markPolygonNeedsUpdating();
    }

    _detectShapeDebouncer?.cancel();
    _detectShapeDebouncer = null;
    _detectShape();

    final rawStroke = super.onDragEnd();
    if (rawStroke == null) return null;
    assert(rawStroke.options.isComplete == true);

    // Hybrid A+B smart recognizer: personal `$P` custom templates first, then
    // geometric feature recognition, falling back to Saber's built-in $1.
    final customTemplates = SmartShapeRecognizer.decodeTemplates(
      stows.customShapeTemplatesJson.value,
    );
    final smartPts = [for (final p in rawStroke.rawPoints) Offset(p.x, p.y)];
    final threshold = switch (recognitionStrictness) {
      0 => 0.17,
      2 => 0.095,
      _ => 0.135,
    };
    final smartMatch = SmartShapeRecognizer.recognize(
      [smartPts],
      customTemplates: customTemplates,
      customMatchThreshold: threshold,
    );
    if (smartMatch != null) {
      final opts = _crispOptions();
      switch (smartMatch.kind) {
        case SmartShapeKind.customTemplate:
          lastRecognizedLabel = smartMatch.templateName;
          final built = <Stroke>[
            for (final s in smartMatch.allStrokes)
              Stroke(
                color: color,
                pressureEnabled: false,
                options: opts.copyWith(),
                pageIndex: rawStroke.pageIndex,
                page: rawStroke.page,
                toolId: toolId,
              )..addPoints(s),
          ];
          if (built.length > 1) {
            pendingExtraStrokes.addAll(built.skip(1));
          }
          return built.first;
        case SmartShapeKind.rectangle:
          lastRecognizedLabel = '矩形';
          return RectangleStroke(
            color: color,
            pressureEnabled: false,
            options: opts,
            pageIndex: rawStroke.pageIndex,
            page: rawStroke.page,
            toolId: toolId,
            rect: smartMatch.bounds!,
          );
        case SmartShapeKind.circle:
          lastRecognizedLabel = '圆形';
          return CircleStroke(
            color: color,
            pressureEnabled: false,
            options: opts,
            pageIndex: rawStroke.pageIndex,
            page: rawStroke.page,
            toolId: toolId,
            center: smartMatch.circleCenter!,
            radius: smartMatch.circleRadius!,
          );
        case SmartShapeKind.line:
          lastRecognizedLabel = '直线';
        case SmartShapeKind.diamond:
          lastRecognizedLabel = '菱形';
        case SmartShapeKind.oval:
          lastRecognizedLabel = '椭圆';
        case SmartShapeKind.triangle:
          lastRecognizedLabel = '三角形';
        case SmartShapeKind.rightTriangle:
          lastRecognizedLabel = '直角三角';
        case SmartShapeKind.quad:
          lastRecognizedLabel = '四边形';
      }
      return Stroke(
        color: color,
        pressureEnabled: false,
        options: opts,
        pageIndex: rawStroke.pageIndex,
        page: rawStroke.page,
        toolId: toolId,
      )..addPoints(smartMatch.points);
    }

    final detectedShape = ShapePen.detectedShape;
    ShapePen.detectedShape = null;

    if (detectedShape == null) return rawStroke;

    switch (detectedShape.name) {
      case null:
        log.info('Detected unknown shape');
        return rawStroke;
      case DefaultUnistrokeNames.line:
        log.info('Detected line');
        return rawStroke..convertToLine();
      case DefaultUnistrokeNames.rectangle:
        final rect = detectedShape.convertToRect();
        log.info('Detected rectangle: $rect');
        return RectangleStroke(
          color: color,
          pressureEnabled: pressureEnabled,
          options: rawStroke.options,
          pageIndex: rawStroke.pageIndex,
          page: rawStroke.page,
          toolId: toolId,
          rect: rect,
        );
      case DefaultUnistrokeNames.circle:
        final (center, radius) = detectedShape.convertToCircle();
        log.info('Detected circle: c=$center, r=$radius');
        return CircleStroke(
          color: color,
          pressureEnabled: pressureEnabled,
          options: rawStroke.options,
          pageIndex: rawStroke.pageIndex,
          page: rawStroke.page,
          toolId: toolId,
          radius: radius,
          center: center,
        );
      case DefaultUnistrokeNames.triangle:
      case DefaultUnistrokeNames.star:
        final polygon = detectedShape.convertToCanonicalPolygon();
        log.info('Detected ${detectedShape.name}');
        return Stroke(
          color: color,
          pressureEnabled: pressureEnabled,
          options: rawStroke.options,
          pageIndex: rawStroke.pageIndex,
          page: rawStroke.page,
          toolId: toolId,
        )..addPoints(polygon);
    }
  }

  StrokeOptions _crispOptions() => StrokeOptions(
    size: options.size,
    thinning: 0,
    smoothing: 0.0,
    streamline: 0.0,
    simulatePressure: false,
    isComplete: true,
  );

  /// Builds aspect-preserved crisp vector strokes from a custom template
  /// fitted inside the box from [start] to [end].
  List<Stroke> _buildCustomTemplateStrokes(
    CustomShapeTemplate tpl,
    Offset start,
    Offset end,
  ) {
    final page = _dragPage;
    if (page == null) return const [];
    final rect = Rect.fromPoints(start, end);
    final fitted = fitTemplateStrokesToRect(tpl, rect);
    if (fitted.isEmpty) return const [];
    final opts = _crispOptions();
    return [
      for (final pts in fitted)
        Stroke(
          color: color,
          pressureEnabled: false,
          options: opts.copyWith(),
          pageIndex: _dragPageIndex,
          page: page,
          toolId: toolId,
        )..addPoints(pts),
    ];
  }

  /// Fits [tpl]'s canonical strokes into [rect].
  ///
  /// For wide underline/wave templates (e.g. `波浪重点线` or aspect >= 2.2),
  /// stretches horizontally along `rect.width` with clean periodic height so
  /// dragging wide produces a crisp horizontal underline instead of shrinking
  /// or stretching tall. Other shapes preserve their natural aspect ratio.
  static List<List<Offset>> fitTemplateStrokesToRect(
    CustomShapeTemplate tpl,
    Rect rect,
  ) {
    if (tpl.canonicalStrokes.isEmpty) return const [];

    // Special horizontal periodic wave for `波浪重点线` / wavy underlines.
    if (tpl.name.contains('波浪')) {
      final width = max(12.0, rect.width);
      final amp = rect.height.clamp(4.0, 22.0) / 2;
      final wavelength = max(18.0, amp * 3.8);
      final midY = rect.center.dy;
      final steps = max(16, (width / 3.5).round());
      final pts = <Offset>[
        for (int i = 0; i <= steps; i++)
          () {
            final x = rect.left + width * (i / steps);
            final phase = (x - rect.left) / wavelength * 2 * pi;
            return Offset(x, midY + sin(phase) * amp);
          }(),
      ];
      return [pts];
    }

    double minX = double.infinity, minY = double.infinity;
    double maxX = -double.infinity, maxY = -double.infinity;
    for (final s in tpl.canonicalStrokes) {
      for (final p in s) {
        if (p.dx < minX) minX = p.dx;
        if (p.dy < minY) minY = p.dy;
        if (p.dx > maxX) maxX = p.dx;
        if (p.dy > maxY) maxY = p.dy;
      }
    }
    final tw = max(1e-4, maxX - minX);
    final th = max(1e-4, maxY - minY);
    final isHorizontalStrip = (tw / th) >= 2.2;
    final double drawW;
    final double drawH;
    if (isHorizontalStrip) {
      drawW = max(1.0, rect.width);
      drawH = min(max(8.0, rect.height), max(12.0, drawW * (th / tw) * 1.6));
    } else {
      final scale = min(max(1.0, rect.width) / tw, max(1.0, rect.height) / th);
      drawW = tw * scale;
      drawH = th * scale;
    }
    final ox = rect.center.dx - drawW / 2;
    final oy = rect.center.dy - drawH / 2;

    final out = <List<Offset>>[];
    for (final s in tpl.canonicalStrokes) {
      if (s.length < 2) continue;
      final scaled = [
        for (final p in s)
          Offset(ox + ((p.dx - minX) / tw) * drawW, oy + ((p.dy - minY) / th) * drawH),
      ];
      final dense = <Offset>[scaled.first];
      for (int i = 0; i < scaled.length - 1; i++) {
        final a = scaled[i];
        final b = scaled[i + 1];
        final steps = ((b - a).distance / 12.0).ceil().clamp(1, 10);
        for (int k = 1; k <= steps; k++) {
          dense.add(Offset.lerp(a, b, k / steps)!);
        }
      }
      out.add(dense);
    }
    return out;
  }

  List<Stroke> _buildPresetStrokes(Offset start, Offset end) {
    final page = _dragPage;
    if (page == null) return const [];
    final opts = _crispOptions();
    final rect = Rect.fromPoints(start, end);

    Stroke poly(List<Offset> pts) => Stroke(
      color: color,
      pressureEnabled: false,
      options: opts.copyWith(),
      pageIndex: _dragPageIndex,
      page: page,
      toolId: toolId,
    )..addPoints(pts);

    List<Stroke> dashedPolyline(List<Offset> vertices, {bool closed = false}) {
      final pts = closed ? [...vertices, vertices.first] : vertices;
      final dashLen = max(8.0, options.size * 2.8);
      final gapLen = max(6.0, options.size * 2.0);
      final strokes = <Stroke>[];
      for (int i = 0; i < pts.length - 1; i++) {
        final a = pts[i];
        final b = pts[i + 1];
        final segLen = (b - a).distance;
        if (segLen < 1) continue;
        double d = 0;
        while (d < segLen) {
          final dEnd = min(segLen, d + dashLen);
          final p0 = Offset.lerp(a, b, d / segLen)!;
          final p1 = Offset.lerp(a, b, dEnd / segLen)!;
          strokes.add(poly([p0, p1]));
          d += dashLen + gapLen;
        }
      }
      return strokes;
    }

    switch (activePreset) {
      case PresetShape.freeform:
        return const [];
      case PresetShape.rectangle:
        if (rectCornerRadius > 0 && !dashed) {
          final r = min(
            rectCornerRadius,
            min(rect.width, rect.height) * 0.45,
          );
          final roundedPts = _roundedRectPoints(rect, r);
          return [poly(roundedPts)];
        }
        if (dashed) {
          return dashedPolyline(
            [rect.topLeft, rect.topRight, rect.bottomRight, rect.bottomLeft],
            closed: true,
          );
        }
        return [
          RectangleStroke(
            color: color,
            pressureEnabled: false,
            options: opts,
            pageIndex: _dragPageIndex,
            page: page,
            toolId: toolId,
            rect: rect,
          ),
        ];
      case PresetShape.circle:
        final radius = max(1.0, (end - start).distance / 2);
        final center = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
        if (dashed) {
          final ring = [
            for (int i = 0; i <= 36; i++)
              Offset(
                center.dx + radius * cos(i / 36 * 2 * pi),
                center.dy + radius * sin(i / 36 * 2 * pi),
              ),
          ];
          return dashedPolyline(ring);
        }
        return [
          CircleStroke(
            color: color,
            pressureEnabled: false,
            options: opts,
            pageIndex: _dragPageIndex,
            page: page,
            toolId: toolId,
            center: center,
            radius: radius,
          ),
        ];
      case PresetShape.line:
        if (dashed) return dashedPolyline([start, end]);
        return [poly(_sampleLine(start, end, 10))];
      case PresetShape.arrow:
        return _arrowStrokes(start, end, poly, dashedPolyline, doubleEnded: false);
      case PresetShape.doubleArrow:
        return _arrowStrokes(start, end, poly, dashedPolyline, doubleEnded: true);
      case PresetShape.oval:
        final cx = rect.center.dx;
        final cy = rect.center.dy;
        final rx = max(1.0, rect.width / 2);
        final ry = max(1.0, rect.height / 2);
        final ovalPts = [
          for (int i = 0; i <= 48; i++)
            Offset(
              cx + rx * cos(i / 48 * 2 * pi),
              cy + ry * sin(i / 48 * 2 * pi),
            ),
        ];
        if (dashed) return dashedPolyline(ovalPts);
        return [poly(ovalPts)];
      case PresetShape.triangle:
        final top = Offset(rect.center.dx, rect.top);
        final bl = rect.bottomLeft;
        final br = rect.bottomRight;
        if (dashed) return dashedPolyline([top, br, bl], closed: true);
        return [
          poly([
            ..._sampleLine(top, br, 8),
            ..._sampleLine(br, bl, 8).skip(1),
            ..._sampleLine(bl, top, 8).skip(1),
          ]),
        ];
      case PresetShape.rightTriangle:
        // Respect drag direction in ALL 4 quadrants (right angle stays at
        // `(start.dx, end.dy)` so dragging left/up/down flips naturally).
        final corner = Offset(start.dx, end.dy);
        if (dashed) return dashedPolyline([start, corner, end], closed: true);
        return [
          poly([
            ..._sampleLine(start, corner, 8),
            ..._sampleLine(corner, end, 8).skip(1),
            ..._sampleLine(end, start, 8).skip(1),
          ]),
        ];
      case PresetShape.diamond:
        final t = Offset(rect.center.dx, rect.top);
        final r = Offset(rect.right, rect.center.dy);
        final b = Offset(rect.center.dx, rect.bottom);
        final l = Offset(rect.left, rect.center.dy);
        if (dashed) return dashedPolyline([t, r, b, l], closed: true);
        return [
          poly([
            ..._sampleLine(t, r, 6),
            ..._sampleLine(r, b, 6).skip(1),
            ..._sampleLine(b, l, 6).skip(1),
            ..._sampleLine(l, t, 6).skip(1),
          ]),
        ];
      case PresetShape.coordinate:
        return _coordinateStrokes(start, end, poly);
      case PresetShape.brace:
        return [poly(_directionalBracePoints(start, end))];
    }
  }

  List<Offset> _sampleLine(Offset a, Offset b, int steps) => [
    for (int i = 0; i <= steps; i++) Offset.lerp(a, b, i / steps)!,
  ];

  List<Stroke> _arrowStrokes(
    Offset start,
    Offset end,
    Stroke Function(List<Offset>) poly,
    List<Stroke> Function(List<Offset>, {bool closed}) dashedPolyline, {
    required bool doubleEnded,
  }) {
    final delta = end - start;
    final len = delta.distance;
    if (len < 1) return [poly([start, end])];
    final dir = delta / len;
    final headLen = (len * 0.24 * arrowHeadScale).clamp(8.0, 42.0);
    const angle = 0.45;
    final wEnd1 = end - _rotate(dir, angle) * headLen;
    final wEnd2 = end - _rotate(dir, -angle) * headLen;

    final out = <Stroke>[];
    if (dashed) {
      out.addAll(dashedPolyline([start, end]));
    } else {
      out.add(poly(_sampleLine(start, end, 10)));
    }
    out.add(poly([wEnd1, end, wEnd2]));
    if (doubleEnded) {
      final wStart1 = start + _rotate(dir, angle) * headLen;
      final wStart2 = start + _rotate(dir, -angle) * headLen;
      out.add(poly([wStart1, start, wStart2]));
    }
    return out;
  }

  List<Stroke> _coordinateStrokes(
    Offset start,
    Offset end,
    Stroke Function(List<Offset>) poly,
  ) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final xSign = dx >= 0 ? 1.0 : -1.0;
    final ySign = dy >= 0 ? 1.0 : -1.0;
    final head = (min(dx.abs(), dy.abs()) * 0.14).clamp(8.0, 18.0);

    // X arrow points toward end.dx; Y arrow points toward end.dy.
    final origin = firstQuadrantAxes
        ? start
        : Offset(start.dx + dx * 0.25, start.dy + dy * 0.25);
    final xTail = firstQuadrantAxes ? origin : Offset(start.dx, origin.dy);
    final xTip = Offset(end.dx, origin.dy);
    final yTail = firstQuadrantAxes ? origin : Offset(origin.dx, start.dy);
    final yTip = Offset(origin.dx, end.dy);

    final out = <Stroke>[
      poly(_sampleLine(xTail, xTip, 10)),
      poly([
        xTip + Offset(-xSign * head, -head * 0.55),
        xTip,
        xTip + Offset(-xSign * head, head * 0.55),
      ]),
      poly(_sampleLine(yTail, yTip, 10)),
      poly([
        yTip + Offset(-head * 0.55, -ySign * head),
        yTip,
        yTip + Offset(head * 0.55, -ySign * head),
      ]),
    ];

    if (axisTicks) {
      final tickHalf = max(3.5, options.size * 1.4);
      final count = axisTickCount.clamp(2, 12);
      final xSpan = xTip.dx - origin.dx;
      final ySpan = yTip.dy - origin.dy;
      for (int i = 1; i <= count; i++) {
        final t = i / (count + 1);
        final tx = origin.dx + xSpan * t;
        out.add(poly([Offset(tx, origin.dy - tickHalf), Offset(tx, origin.dy + tickHalf)]));
        final ty = origin.dy + ySpan * t;
        out.add(poly([Offset(origin.dx - tickHalf, ty), Offset(origin.dx + tickHalf, ty)]));
      }
      if (!firstQuadrantAxes) {
        final negCount = max(1, count ~/ 3);
        for (int i = 1; i <= negCount; i++) {
          final t = i / (negCount + 1);
          final ntx = origin.dx + (xTail.dx - origin.dx) * t;
          out.add(poly([Offset(ntx, origin.dy - tickHalf), Offset(ntx, origin.dy + tickHalf)]));
          final nty = origin.dy + (yTail.dy - origin.dy) * t;
          out.add(poly([Offset(origin.dx - tickHalf, nty), Offset(origin.dx + tickHalf, nty)]));
        }
      }
    }
    return out;
  }

  /// Draws `{` when dragging left-to-right, and mirrors to `}` when dragging
  /// right-to-left.
  List<Offset> _directionalBracePoints(Offset start, Offset end) {
    final top = min(start.dy, end.dy);
    final bottom = max(start.dy, end.dy);
    final h = bottom - top;
    final midY = (top + bottom) / 2;
    final midX = (start.dx + end.dx) / 2;
    final r = (h * 0.1).clamp(4.0, 18.0);
    final openSign = end.dx >= start.dx ? 1.0 : -1.0;
    return [
      Offset(end.dx, top),
      Offset(midX + openSign * r * 0.2, top),
      Offset(midX, top + r),
      Offset(midX, midY - r),
      Offset(start.dx, midY),
      Offset(midX, midY + r),
      Offset(midX, bottom - r),
      Offset(midX + openSign * r * 0.2, bottom),
      Offset(end.dx, bottom),
    ];
  }

  List<Offset> _roundedRectPoints(Rect rect, double r) {
    const seg = 5;
    final pts = <Offset>[];
    void arc(Offset c, double startAngle) {
      for (int i = 0; i <= seg; i++) {
        final a = startAngle + (pi / 2) * (i / seg);
        pts.add(Offset(c.dx + r * cos(a), c.dy + r * sin(a)));
      }
    }

    arc(Offset(rect.right - r, rect.top + r), -pi / 2);
    arc(Offset(rect.right - r, rect.bottom - r), 0);
    arc(Offset(rect.left + r, rect.bottom - r), pi / 2);
    arc(Offset(rect.left + r, rect.top + r), pi);
    pts.add(pts.first);
    return pts;
  }

  Offset _rotate(Offset v, double radians) {
    final c = cos(radians);
    final s = sin(radians);
    return Offset(v.dx * c - v.dy * s, v.dx * s + v.dy * c);
  }
}
