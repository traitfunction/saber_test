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
  brace('左大括号', Icons.data_object);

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

  /// Extra strokes produced when matching a multi-stroke custom `$P` template.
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

  Offset? _dragStart;
  Offset? _dragEnd;
  EditorPage? _dragPage;
  int _dragPageIndex = 0;

  Offset? get dragStart => _dragStart;
  Offset? get dragEnd => _dragEnd;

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
    if (activePreset == PresetShape.freeform) {
      super.onDragStart(position, page, pageIndex, pressure);
      return;
    }
    // Keep Pen.currentStroke null during preset drag so the whole page is NOT
    // re-tessellated via perfect_freehand on every 120Hz frame; ShapePreviewOverlay
    // draws the live GPU preview directly until pen-up.
    Pen.currentStroke = null;
  }

  @override
  void onDragUpdate(Offset position, double? pressure) {
    if (activePreset == PresetShape.freeform) {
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
    if (activePreset != PresetShape.freeform) {
      final start = _dragStart;
      final end = _dragEnd;
      _dragStart = null;
      _dragEnd = null;
      Pen.currentStroke = null;
      if (start == null || end == null || (end - start).distance < 4) {
        return null;
      }
      final built = _buildPresetStroke(start, end);
      if (built == null) return null;
      return built
        ..options.isComplete = true
        ..markPolygonNeedsUpdating();
    }

    _detectShapeDebouncer?.cancel();
    _detectShapeDebouncer = null;
    _detectShape();
    pendingExtraStrokes.clear();
    lastRecognizedLabel = null;

    final rawStroke = super.onDragEnd();
    if (rawStroke == null) return null;
    assert(rawStroke.options.isComplete == true);

    // Hybrid A+B smart recognizer: personal `$P` custom templates first, then
    // geometric feature recognition (line/rect/diamond/circle/oval/triangle/
    // rightTriangle/quad), falling back to Saber's built-in $1 recognizer.
    final customTemplates = SmartShapeRecognizer.decodeTemplates(
      stows.customShapeTemplatesJson.value,
    );
    final smartPts = [
      for (final p in rawStroke.rawPoints) Offset(p.x, p.y),
    ];
    final smartMatch = SmartShapeRecognizer.recognize(
      [smartPts],
      customTemplates: customTemplates,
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

  Stroke? _buildPresetStroke(Offset start, Offset end) {
    final page = _dragPage;
    if (page == null) return null;
    final opts = _crispOptions();
    final rect = Rect.fromPoints(start, end);

    Stroke poly(List<Offset> pts) {
      return Stroke(
        color: color,
        pressureEnabled: false,
        options: opts,
        pageIndex: _dragPageIndex,
        page: page,
        toolId: toolId,
      )..addPoints(pts);
    }

    switch (activePreset) {
      case PresetShape.freeform:
        return null;
      case PresetShape.rectangle:
        return RectangleStroke(
          color: color,
          pressureEnabled: false,
          options: opts,
          pageIndex: _dragPageIndex,
          page: page,
          toolId: toolId,
          rect: rect,
        );
      case PresetShape.circle:
        final radius = (end - start).distance / 2;
        final center = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
        return CircleStroke(
          color: color,
          pressureEnabled: false,
          options: opts,
          pageIndex: _dragPageIndex,
          page: page,
          toolId: toolId,
          center: center,
          radius: max(1.0, radius),
        );
      case PresetShape.line:
        return poly(_sampleLine(start, end, 10));
      case PresetShape.arrow:
        return poly(_arrowPoints(start, end, doubleEnded: false));
      case PresetShape.doubleArrow:
        return poly(_arrowPoints(start, end, doubleEnded: true));
      case PresetShape.oval:
        final cx = rect.center.dx;
        final cy = rect.center.dy;
        final rx = max(1.0, rect.width / 2);
        final ry = max(1.0, rect.height / 2);
        return poly([
          for (int i = 0; i <= 48; i++)
            Offset(
              cx + rx * cos(i / 48 * 2 * pi),
              cy + ry * sin(i / 48 * 2 * pi),
            ),
        ]);
      case PresetShape.triangle:
        final top = Offset(rect.center.dx, rect.top);
        final bl = rect.bottomLeft;
        final br = rect.bottomRight;
        return poly([
          ..._sampleLine(top, br, 8),
          ..._sampleLine(br, bl, 8).skip(1),
          ..._sampleLine(bl, top, 8).skip(1),
        ]);
      case PresetShape.rightTriangle:
        final tl = rect.topLeft;
        final bl = rect.bottomLeft;
        final br = rect.bottomRight;
        return poly([
          ..._sampleLine(tl, bl, 8),
          ..._sampleLine(bl, br, 8).skip(1),
          ..._sampleLine(br, tl, 8).skip(1),
        ]);
      case PresetShape.diamond:
        final t = Offset(rect.center.dx, rect.top);
        final r = Offset(rect.right, rect.center.dy);
        final b = Offset(rect.center.dx, rect.bottom);
        final l = Offset(rect.left, rect.center.dy);
        return poly([
          ..._sampleLine(t, r, 6),
          ..._sampleLine(r, b, 6).skip(1),
          ..._sampleLine(b, l, 6).skip(1),
          ..._sampleLine(l, t, 6).skip(1),
        ]);
      case PresetShape.coordinate:
        return poly(_coordinateAxesPoints(rect));
      case PresetShape.brace:
        return poly(_leftBracePoints(rect));
    }
  }

  List<Offset> _sampleLine(Offset a, Offset b, int steps) => [
    for (int i = 0; i <= steps; i++) Offset.lerp(a, b, i / steps)!,
  ];

  List<Offset> _arrowPoints(
    Offset start,
    Offset end, {
    required bool doubleEnded,
  }) {
    final delta = end - start;
    final len = delta.distance;
    if (len < 1) return [start, end];
    final dir = delta / len;
    final headLen = (len * 0.24).clamp(10.0, 26.0);
    final angle = 0.45;
    final wEnd1 = end - _rotate(dir, angle) * headLen;
    final wEnd2 = end - _rotate(dir, -angle) * headLen;

    final pts = <Offset>[];
    if (doubleEnded) {
      final wStart1 = start + _rotate(dir, angle) * headLen;
      final wStart2 = start + _rotate(dir, -angle) * headLen;
      pts
        ..addAll(_sampleLine(wStart1, start, 3))
        ..addAll(_sampleLine(start, wStart2, 3).skip(1))
        ..addAll(_sampleLine(wStart2, start, 3).skip(1));
    }
    pts
      ..addAll(_sampleLine(start, end, 10))
      ..addAll(_sampleLine(end, wEnd1, 3).skip(1))
      ..addAll(_sampleLine(wEnd1, end, 3).skip(1))
      ..addAll(_sampleLine(end, wEnd2, 3).skip(1))
      ..addAll(_sampleLine(wEnd2, end, 3).skip(1));
    return pts;
  }

  List<Offset> _coordinateAxesPoints(Rect rect) {
    final yMid = rect.top + rect.height * 0.65;
    final xMid = rect.left + rect.width * 0.22;
    final head = (min(rect.width, rect.height) * 0.14).clamp(8.0, 16.0);
    final xLeft = Offset(rect.left, yMid);
    final xRight = Offset(rect.right, yMid);
    final origin = Offset(xMid, yMid);
    final yBottom = Offset(xMid, rect.bottom);
    final yTop = Offset(xMid, rect.top);

    return [
      ..._sampleLine(xLeft, xRight, 10),
      ..._sampleLine(xRight, xRight + Offset(-head, -head * 0.55), 2).skip(1),
      ..._sampleLine(xRight + Offset(-head, -head * 0.55), xRight, 2).skip(1),
      ..._sampleLine(xRight, xRight + Offset(-head, head * 0.55), 2).skip(1),
      ..._sampleLine(xRight + Offset(-head, head * 0.55), xRight, 2).skip(1),
      ..._sampleLine(xRight, origin, 6).skip(1),
      ..._sampleLine(origin, yBottom, 4).skip(1),
      ..._sampleLine(yBottom, yTop, 10).skip(1),
      ..._sampleLine(yTop, yTop + Offset(-head * 0.55, head), 2).skip(1),
      ..._sampleLine(yTop + Offset(-head * 0.55, head), yTop, 2).skip(1),
      ..._sampleLine(yTop, yTop + Offset(head * 0.55, head), 2).skip(1),
    ];
  }

  List<Offset> _leftBracePoints(Rect rect) {
    final midX = rect.center.dx;
    final midY = rect.center.dy;
    final r = (rect.height * 0.1).clamp(4.0, 18.0);
    return [
      Offset(rect.right, rect.top),
      Offset(midX + r * 0.2, rect.top),
      Offset(midX, rect.top + r),
      Offset(midX, midY - r),
      Offset(rect.left, midY),
      Offset(midX, midY + r),
      Offset(midX, rect.bottom - r),
      Offset(midX + r * 0.2, rect.bottom),
      Offset(rect.right, rect.bottom),
    ];
  }

  Offset _rotate(Offset v, double radians) {
    final c = cos(radians);
    final s = sin(radians);
    return Offset(v.dx * c - v.dy * s, v.dx * s + v.dy * c);
  }
}
