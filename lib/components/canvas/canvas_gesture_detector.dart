import 'dart:async';
import 'dart:collection';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:keybinder/keybinder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/hud/canvas_hud.dart';
import 'package:saber/components/canvas/interactive_canvas.dart';
import 'package:saber/components/canvas/page_layout_calculator.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/extensions/change_notifier_extensions.dart';
import 'package:saber/data/extensions/matrix4_extensions.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:vector_math/vector_math_64.dart';

class CanvasGestureDetector extends StatefulWidget {
  new({
    super.key,
    required this.filePath,
    required this.isDrawGesture,
    this.onInteractionEnd,
    required this.onDrawStart,
    required this.onDrawUpdate,
    required this.onDrawEnd,
    required this.updatePointerData,
    required this.onHovering,
    required this.onHoveringEnd,
    required this.onStylusButtonChanged,
    required this.undo,
    required this.redo,
    required this.pages,
    required this.initialPageIndex,
    required this.pageBuilder,
    required this.placeholderPageBuilder,
    required this.isTextEditing,
    this.scrollAxis = Axis.vertical,
    this.onAppendPage,
    this.onQuickTap,
    this.onHoverPosition,
    TransformationController? transformationController,
  }) : _transformationController =
           transformationController ?? TransformationController();

  final String filePath;

  final bool Function(ScaleStartDetails scaleDetails) isDrawGesture;
  final ValueChanged<ScaleEndDetails>? onInteractionEnd;
  final ValueChanged<ScaleStartDetails> onDrawStart;
  final ValueChanged<ScaleUpdateDetails> onDrawUpdate;
  final ValueChanged<ScaleEndDetails> onDrawEnd;

  /// Called when the pressure of the stylus changes.
  /// The [pressure] value is normalized into a range of 0 to 1.
  final void Function(PointerDeviceKind kind, double? pressure)
  updatePointerData;
  final VoidCallback onHovering;
  final VoidCallback onHoveringEnd;
  final ValueChanged<bool> onStylusButtonChanged;

  final VoidCallback undo;
  final VoidCallback redo;

  final List<EditorPage> pages;
  final int? initialPageIndex;
  final Widget Function(BuildContext context, int pageIndex) pageBuilder;
  final Widget Function(BuildContext context, int pageIndex)
  placeholderPageBuilder;

  final bool Function() isTextEditing;
  final Axis scrollAxis;
  final VoidCallback? onAppendPage;
  final void Function(Offset globalPosition, PointerDeviceKind kind)? onQuickTap;
  final void Function(Offset globalPosition)? onHoverPosition;

  late final TransformationController _transformationController;

  @override
  State<CanvasGestureDetector> createState() => CanvasGestureDetectorState();

  static const kMinScale = 0.3;
  static const kMaxScale = 10.0;

  /// Clears cached scroll/zoom transform for [filePath] (e.g. on axis change).
  static void clearTransformCache(String filePath) {
    CanvasTransformCache.remove(filePath);
  }

  static double getTopOfPage({
    required int pageIndex,
    required List<EditorPage> pages,
    required double screenWidth,
    double? screenHeight,
    Axis axis = Axis.vertical,
  }) {
    return PageLayoutCalculator.getOffsetOfPage(
      pageIndex: pageIndex,
      pageSizes: pages.map((p) => p.size).toList(),
      viewportSize: Size(screenWidth, screenHeight ?? screenWidth),
      axis: axis,
      pageGap: Editor.gapBetweenPages,
    );
  }

  static void scrollToPage({
    required int pageIndex,
    required List<EditorPage> pages,
    required double screenWidth,
    double? screenHeight,
    Axis axis = Axis.vertical,
    double? yRatio,
    required TransformationController transformationController,
  }) {
    final translation = PageLayoutCalculator.translationForPage(
      pageIndex: pageIndex,
      pageSizes: pages.map((p) => p.size).toList(),
      viewportSize: Size(screenWidth, screenHeight ?? screenWidth),
      axis: axis,
      pageGap: Editor.gapBetweenPages,
      yRatio: yRatio,
    );
    transformationController.value = Matrix4.translationValues(
      translation.dx,
      translation.dy,
      0,
    );
  }

  static int getPageIndex({
    required double scrollY,
    required List<EditorPage> pages,
    required double screenWidth,
    double? screenHeight,
    Axis axis = Axis.vertical,
  }) {
    return PageLayoutCalculator.getPageIndexFromOffset(
      scrollOffset: scrollY,
      pageSizes: pages.map((p) => p.size).toList(),
      viewportSize: Size(screenWidth, screenHeight ?? screenWidth),
      axis: axis,
      pageGap: Editor.gapBetweenPages,
    );
  }
}

class CanvasGestureDetectorState extends State<CanvasGestureDetector> {
  late var containerBounds = const BoxConstraints();

  /// If zooming is locked, this is the zoom level.
  /// Otherwise, this is null.
  late double? zoomLockedValue = stows.lastZoomLock.value
      ? widget._transformationController.value.approxScale
      : null;

  /// Whether single-finger panning is locked.
  /// Two-finger panning is always enabled.
  late bool singleFingerPanLock = stows.lastSingleFingerPanLock.value;

  /// Whether panning is locked to being horizontal or vertical.
  /// Otherwise, panning can be done in any (i.e. diagonal) direction.
  late bool axisAlignedPanLock = stows.lastAxisAlignedPanLock.value;

  void zoomIn() => widget._transformationController.value =
      setZoom(
        scaleDelta: 0.1,
        transformation: widget._transformationController.value,
        containerBounds: containerBounds,
      ) ??
      widget._transformationController.value;
  void zoomOut() => widget._transformationController.value =
      setZoom(
        scaleDelta: -0.1,
        transformation: widget._transformationController.value,
        containerBounds: containerBounds,
      ) ??
      widget._transformationController.value;
  @visibleForTesting
  static Matrix4? setZoom({
    required double scaleDelta,
    required Matrix4 transformation,
    required BoxConstraints containerBounds,
  }) {
    final oldScale = transformation.approxScale;
    final newScale = oldScale + scaleDelta;

    if (newScale < CanvasGestureDetector.kMinScale) return null;
    if (newScale > CanvasGestureDetector.kMaxScale) return null;

    final center = Vector3(
      containerBounds.maxWidth / 2,
      containerBounds.maxHeight / 2,
      0,
    );
    final translation =
        (transformation.getTranslation() - center) * (newScale / oldScale) +
        center;

    return Matrix4.translation(translation)
      ..scaleByDouble(newScale, newScale, newScale, 1);
  }

  final Map<AxisDirection, Timer> _arrowKeyPanTimers = {};
  void arrowKeyPan(AxisDirection direction, bool pressed) {
    _arrowKeyPanTimers.remove(direction)?.cancel();
    if (!pressed) return;

    // arrow keys are used to navigate around text
    if (widget.isTextEditing()) return;

    _arrowKeyPanNow(direction);

    // Wait for 200ms, then pan every 100ms
    const ms100 = Duration(milliseconds: 100);
    const ms200 = Duration(milliseconds: 200);
    _arrowKeyPanTimers[direction] = Timer(ms200, () {
      _arrowKeyPanTimers[direction] = Timer.periodic(ms100, (_) {
        _arrowKeyPanNow(direction);
      });
    });
  }

  void _arrowKeyPanNow(AxisDirection direction) {
    final transformation = widget._transformationController.value;
    const panAmount = 50.0;

    transformation.leftTranslateByDouble(
      switch (direction) {
        .left => panAmount,
        .right => -panAmount,
        .up => 0.0,
        .down => 0.0,
      },
      switch (direction) {
        .left => 0.0,
        .right => 0.0,
        .up => panAmount,
        .down => -panAmount,
      },
      0,
      1,
    );
    widget._transformationController.notifyListenersPlease();
  }

  var _setupKeybindings = false;
  late Keybinding _ctrlPlus, _ctrlEquals, _ctrlMinus;
  late Keybinding _leftKey, _rightKey, _upKey, _downKey;
  void _assignKeybindings() {
    _ctrlPlus = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.add),
    ], inclusive: true);
    _ctrlEquals = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.equal),
    ], inclusive: true);
    _ctrlMinus = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.minus),
    ], inclusive: true);
    Keybinder.bind(_ctrlPlus, zoomIn);
    Keybinder.bind(_ctrlEquals, zoomIn);
    Keybinder.bind(_ctrlMinus, zoomOut);

    _leftKey = Keybinding([
      KeyCode.from(LogicalKeyboardKey.arrowLeft),
    ], inclusive: true);
    _rightKey = Keybinding([
      KeyCode.from(LogicalKeyboardKey.arrowRight),
    ], inclusive: true);
    _upKey = Keybinding([
      KeyCode.from(LogicalKeyboardKey.arrowUp),
    ], inclusive: true);
    _downKey = Keybinding([
      KeyCode.from(LogicalKeyboardKey.arrowDown),
    ], inclusive: true);
    Keybinder.bind(_leftKey, (bool pressed) => arrowKeyPan(.left, pressed));
    Keybinder.bind(_rightKey, (bool pressed) => arrowKeyPan(.right, pressed));
    Keybinder.bind(_upKey, (bool pressed) => arrowKeyPan(.up, pressed));
    Keybinder.bind(_downKey, (bool pressed) => arrowKeyPan(.down, pressed));

    _setupKeybindings = true;
  }

  void _removeKeybindings() {
    if (!_setupKeybindings) return;
    _setupKeybindings = false;

    Keybinder.remove(_ctrlPlus);
    Keybinder.remove(_ctrlEquals);
    Keybinder.remove(_ctrlMinus);

    Keybinder.remove(_leftKey);
    Keybinder.remove(_rightKey);
    Keybinder.remove(_upKey);
    Keybinder.remove(_downKey);
    _arrowKeyPanTimers.forEach((_, timer) => timer.cancel());
  }

  @override
  void initState() {
    setInitialTransform();
    widget._transformationController.addListener(onTransformChanged);
    _assignKeybindings();
    super.initState();
  }

  /// When the widget is created, we still have an empty coreInfo.
  /// Wait for note to be loaded before setting the initial transform.
  @override
  void didUpdateWidget(CanvasGestureDetector oldWidget) {
    if (oldWidget.initialPageIndex != widget.initialPageIndex ||
        oldWidget.filePath != widget.filePath) {
      setInitialTransform();
    } else if (oldWidget.scrollAxis != widget.scrollAxis) {
      CanvasTransformCache.remove(widget.filePath);
    }
    super.didUpdateWidget(oldWidget);
  }

  /// Sets the initial transform so that we're scrolled to the correct page.
  /// Has no effect if note hasn't yet loaded or if the user has already scrolled.
  void setInitialTransform() {
    // wait for note to be loaded
    if (widget.filePath.isEmpty) return;

    // don't override user's scroll
    if (!widget._transformationController.value.isIdentity()) return;

    final transformCacheItem = CanvasTransformCache.get(widget.filePath);

    if (transformCacheItem != null &&
        transformCacheItem.axis == widget.scrollAxis) {
      // if we're opening the same note with the same axis, restore the last transform
      widget._transformationController.value = transformCacheItem.transform;
      if (zoomLockedValue != null) {
        zoomLockedValue = transformCacheItem.transform.approxScale;
      }
    } else if (widget.initialPageIndex != null) {
      // if we're opening a different note, scroll to the last recorded page
      final size = MediaQuery.sizeOf(context);
      CanvasGestureDetector.scrollToPage(
        pageIndex: widget.initialPageIndex!,
        pages: widget.pages,
        screenWidth: size.width,
        screenHeight: size.height,
        axis: widget.scrollAxis,
        transformationController: widget._transformationController,
      );
    }
  }

  Timer? _snapZoomTimer;

  /// Corrects the transform if it's out of bounds.
  /// If the scale is less than 1, centers the pages horizontally.
  /// Otherwise, prevents the user from scrolling past the edges.
  void onTransformChanged() {
    final scale = widget._transformationController.value.approxScale;
    final translation = widget._transformationController.value.getTranslation();

    double adjustmentX = 0;
    double adjustmentY = 0;

    // snap to 1.0x zoom
    _snapZoomTimer?.cancel();
    final diffFrom1 = (scale - 1).abs();
    // allow 0.001 leeway for floating point error
    if (diffFrom1 < 0.05 && diffFrom1 > 0.001)
      _snapZoomTimer = Timer(const Duration(milliseconds: 200), resetZoom);

    if (widget.scrollAxis == Axis.vertical) {
      if (scale < 1) {
        // horizontally center pages if zoomed out
        final center = containerBounds.maxWidth * (1 - scale) / 2;
        adjustmentX = center - translation.x;
      } else {
        // if zoomed in, don't allow scrolling past the edges
        late final minX = containerBounds.maxWidth * (1 - scale);
        if (translation.x > 0) {
          adjustmentX = -translation.x;
        } else if (translation.x < minX) {
          adjustmentX = minX - translation.x;
        }

        if (translation.y > 0) {
          adjustmentY = -translation.y;
        }
      }
    } else {
      // Horizontal layout: allow free continuous scrolling along X (even staying
      // between two pages), while keeping Y centered or within bounds.
      if (scale < 1) {
        final centerY = containerBounds.maxHeight * (1 - scale) / 2;
        adjustmentY = centerY - translation.y;
      } else {
        late final minY = containerBounds.maxHeight * (1 - scale);
        if (translation.y > 0) {
          adjustmentY = -translation.y;
        } else if (translation.y < minY) {
          adjustmentY = minY - translation.y;
        }
      }
      if (translation.x > 0) {
        adjustmentX = -translation.x;
      }
    }

    if (adjustmentX.abs() > 0.1 || adjustmentY.abs() > 0.1) {
      widget._transformationController.value.leftTranslateByDouble(
        adjustmentX,
        adjustmentY,
        0,
        1,
      );
    }
  }

  /// Resets the zoom level to 1.0x
  void resetZoom() {
    final transformation = widget._transformationController.value;
    final scale = transformation.approxScale;
    if (scale == 1) return;

    widget._transformationController.value =
        setZoom(
          scaleDelta: 1 - scale,
          transformation: transformation,
          containerBounds: containerBounds,
        ) ??
        transformation;
  }

  static const int _stylusEraserButtonMask =
      kSecondaryButton | kPrimaryStylusButton | kSecondaryStylusButton;

  bool _isStylusEraserPressed(PointerEvent event) {
    return event.kind == .invertedStylus ||
        (event.buttons & _stylusEraserButtonMask) != 0;
  }

  void _logSpen(String phase, PointerEvent event, bool pressed) {
    if (!stows.spenDebugLog.value) return;
    debugPrint(
      'SPEN_DEBUG phase=$phase kind=${event.kind.name} '
      'buttons=0x${event.buttons.toRadixString(16)} '
      'pressed=$pressed pressure=${event.pressure.toStringAsFixed(3)} '
      'synth=${event.synthesized}',
    );
  }

  final _pointerDownPos = <int, Offset>{};
  final _pointerDownTime = <int, DateTime>{};

  void _listenerPointerEvent(PointerEvent event) {
    if (event is PointerDownEvent) {
      _pointerDownPos[event.pointer] = event.position;
      _pointerDownTime[event.pointer] = DateTime.now();
    }
    final isStylus =
        event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus;
    if (isStylus &&
        (event is PointerDownEvent || event is PointerMoveEvent)) {
      _detectStylusButton(
        event,
        phase: event is PointerDownEvent ? 'down' : 'move',
      );
    }

    final double? pressure;
    if (isStylus) {
      if (event.pressureMin != event.pressureMax) {
        pressure = _inverseLerp(
          event.pressure,
          min: event.pressureMin,
          max: event.pressureMax,
        );
      } else {
        // Detected as stylus, but no pressure values
        pressure = null;
      }
    } else {
      pressure = null;
    }
    widget.updatePointerData(event.kind, pressure);

    if (isStylus &&
        stows.autoDisableFingerDrawingWhenStylusDetected.value &&
        // Don't change if the user has a fixed value for finger drawing
        !stows.hideFingerDrawingToggle.value) {
      stows.editorFingerDrawing.value = false;
    }
  }

  var stylusButtonWasPressed = false;

  void _listenerPointerHoverEvent(PointerEvent event) {
    if (event.kind != .stylus && event.kind != .invertedStylus) return;

    // Apparently flutter synthesizes a hover event on pointer down,
    // so these are used to detect when hovering ends
    if (event.synthesized) {
      widget.onHoveringEnd();
    } else {
      widget.onHovering();
      widget.onHoverPosition?.call(event.position);
    }

    _detectStylusButton(event, phase: 'hover');
  }

  void _detectStylusButton(PointerEvent event, {String phase = 'detect'}) {
    final pressed = _isStylusEraserPressed(event);
    _logSpen(phase, event, pressed);
    if (stylusButtonWasPressed != pressed) {
      stylusButtonWasPressed = pressed;
      widget.onStylusButtonChanged(pressed);
    }
  }

  void _listenerPointerUpEvent(PointerEvent event) {
    final downPos = _pointerDownPos.remove(event.pointer);
    final downTime = _pointerDownTime.remove(event.pointer);
    if (downPos != null && downTime != null) {
      final moved = (event.position - downPos).distance;
      final elapsed = DateTime.now().difference(downTime);
      if (moved < 12.0 && elapsed.inMilliseconds < 350) {
        widget.onQuickTap?.call(event.position, event.kind);
      }
    }
    if (event.kind != .stylus && event.kind != .invertedStylus) {
      widget.onHoveringEnd();
    }
    widget.updatePointerData(event.kind, null);
    final stillHeld =
        event.kind == .stylus &&
        (event.buttons & _stylusEraserButtonMask) != 0;
    _logSpen('up', event, stillHeld);
    if (stylusButtonWasPressed && !stillHeld) {
      stylusButtonWasPressed = false;
      widget.onStylusButtonChanged(false);
    }
  }

  void _listenerPointerCancelEvent(PointerCancelEvent event) {
    _pointerDownPos.remove(event.pointer);
    _pointerDownTime.remove(event.pointer);
    widget.onHoveringEnd();
    widget.updatePointerData(event.kind, null);
    _logSpen('cancel', event, false);
    if (stylusButtonWasPressed) {
      stylusButtonWasPressed = false;
      widget.onStylusButtonChanged(false);
    }
  }

  void _handleInteractionEnd(ScaleEndDetails details) {
    widget.onInteractionEnd?.call(details);
    if (!stows.editorSoftSnap.value) return;

    final velocity = widget.scrollAxis == Axis.vertical
        ? details.velocity.pixelsPerSecond.dy.abs()
        : details.velocity.pixelsPerSecond.dx.abs();
    // Only apply gentle soft-snap when the user nearly stopped near an edge.
    if (velocity > 120) return;

    final transform = widget._transformationController.value;
    final scale = transform.approxScale;
    final translation = transform.getTranslation();
    final currentOffset = widget.scrollAxis == Axis.vertical
        ? -translation.y / scale
        : -translation.x / scale;
    final pageSizes = widget.pages.map((p) => p.size).toList();
    final viewportSize = Size(
      containerBounds.maxWidth,
      containerBounds.maxHeight,
    );
    final rawSnapTarget = PageLayoutCalculator.computeSoftSnapOffset(
      currentOffset: currentOffset,
      pageSizes: pageSizes,
      viewportSize: viewportSize,
      axis: widget.scrollAxis,
      pageGap: Editor.gapBetweenPages,
    );
    if (rawSnapTarget == null) return;
    final totalExtent = PageLayoutCalculator.getTotalExtent(
      pageSizes: pageSizes,
      viewportSize: viewportSize,
      axis: widget.scrollAxis,
      pageGap: Editor.gapBetweenPages,
    );
    final axisViewport = widget.scrollAxis == Axis.vertical
        ? containerBounds.maxHeight
        : containerBounds.maxWidth;
    final maxScroll = max(0.0, totalExtent - axisViewport / scale);
    final snapTarget = rawSnapTarget.clamp(0.0, maxScroll);

    final delta = (-snapTarget * scale) -
        (widget.scrollAxis == Axis.vertical ? translation.y : translation.x);
    if (widget.scrollAxis == Axis.vertical) {
      transform.leftTranslateByDouble(0, delta, 0, 1);
    } else {
      transform.leftTranslateByDouble(delta, 0, 0, 1);
    }
    widget._transformationController.notifyListenersPlease();
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);

    return Stack(
      children: [
        MouseRegion(
          opaque: false,
          onExit: (_) => widget.onHoveringEnd(),
          child: Listener(
            onPointerDown: _listenerPointerEvent,
            onPointerMove: _listenerPointerEvent,
            onPointerUp: _listenerPointerUpEvent,
            onPointerCancel: _listenerPointerCancelEvent,
            onPointerHover: _listenerPointerHoverEvent,
            child: GestureDetector(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints containerBounds) {
                this.containerBounds = containerBounds;

                return InteractiveCanvasViewer.builder(
                  minScale: zoomLockedValue ?? CanvasGestureDetector.kMinScale,
                  maxScale: zoomLockedValue ?? CanvasGestureDetector.kMaxScale,
                  panEnabled: !singleFingerPanLock,
                  panAxis: axisAlignedPanLock ? .aligned : .free,
                  unconstrainedWidth: widget.scrollAxis == Axis.horizontal,

                  // Smoother scrolling fling gesture than the default
                  interactionEndFrictionCoefficient: 0.1,

                  // Allow generous horizontal margin in horizontal mode (and
                  // vertical margin in vertical mode) so pages can freely pan
                  // and park anywhere between two pages.
                  boundaryMargin: widget.scrollAxis == Axis.vertical
                      ? .symmetric(
                          vertical: 0,
                          horizontal: screenSize.width * 2,
                        )
                      : .symmetric(
                          vertical: screenSize.height * 2,
                          horizontal: 0,
                        ),

                  transformationController: widget._transformationController,

                  isDrawGesture: widget.isDrawGesture,
                  onInteractionEnd: _handleInteractionEnd,
                  onDrawStart: widget.onDrawStart,
                  onDrawUpdate: widget.onDrawUpdate,
                  onDrawEnd: widget.onDrawEnd,

                  builder: (BuildContext context, Quad viewport) {
                    return _PagesBuilder(
                      pages: widget.pages,
                      pageBuilder: widget.pageBuilder,
                      placeholderPageBuilder: widget.placeholderPageBuilder,
                      boundingBox: _axisAlignedBoundingBox(viewport),
                      containerWidth: containerBounds.maxWidth,
                      containerHeight: containerBounds.maxHeight,
                      scrollAxis: widget.scrollAxis,
                      onAppendPage: widget.onAppendPage,
                    );
                  },
                );
              },
            ),
          ),
        ),
        ),
        Positioned.fill(
          child: CanvasHud(
            transformationController: widget._transformationController,
            zoomLock: zoomLockedValue != null,
            setZoomLock: (bool zoomLock) => setState(() {
              zoomLockedValue = zoomLock
                  ? widget._transformationController.value.approxScale
                  : null;
              stows.lastZoomLock.value = zoomLock;
            }),
            resetZoom: zoomLockedValue != null ? null : resetZoom,
            singleFingerPanLock: singleFingerPanLock,
            setSingleFingerPanLock: (bool singleFingerPanLock) => setState(() {
              this.singleFingerPanLock = singleFingerPanLock;
              stows.lastSingleFingerPanLock.value = singleFingerPanLock;
            }),
            axisAlignedPanLock: axisAlignedPanLock,
            setAxisAlignedPanLock: (bool axisAlignedPanLock) => setState(() {
              this.axisAlignedPanLock = axisAlignedPanLock;
              stows.lastAxisAlignedPanLock.value = axisAlignedPanLock;
            }),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    CanvasTransformCache.add(
      widget.filePath,
      widget._transformationController.value,
      axis: widget.scrollAxis,
    );
    widget._transformationController.removeListener(onTransformChanged);
    widget._transformationController.dispose();
    _removeKeybindings();
    super.dispose();
  }

  /// Returns the axis aligned bounding box for the given Quad,
  /// which might not be axis aligned.
  /// From https://api.flutter.dev/flutter/widgets/InteractiveViewer/builder.html
  static Rect _axisAlignedBoundingBox(Quad quad) {
    final List<Vector3> points = [
      quad.point0,
      quad.point1,
      quad.point2,
      quad.point3,
    ];

    final left = points.map((point) => point.x).reduce(min);
    final right = points.map((point) => point.x).reduce(max);
    final top = points.map((point) => point.y).reduce(min);
    final bottom = points.map((point) => point.y).reduce(max);

    return .fromLTRB(left, top, right, bottom);
  }
}

class _PagesBuilder extends StatelessWidget {
  const new({
    required this.pages,
    required this.pageBuilder,
    required this.placeholderPageBuilder,
    required this.boundingBox,
    required this.containerWidth,
    required this.containerHeight,
    required this.scrollAxis,
    this.onAppendPage,
  });

  final List<EditorPage> pages;
  final Widget Function(BuildContext context, int pageIndex) pageBuilder;
  final Widget Function(BuildContext context, int pageIndex)
  placeholderPageBuilder;
  final Rect boundingBox;
  final double containerWidth;
  final double containerHeight;
  final Axis scrollAxis;
  final VoidCallback? onAppendPage;

  @override
  Widget build(BuildContext context) {
    final List<Widget> children = [
      const SizedBox.square(dimension: Editor.gapBetweenPages),
      const SizedBox.square(dimension: Editor.gapBetweenPages),
    ];

    final viewportSize = Size(containerWidth, containerHeight);
    double cursor = Editor.gapBetweenPages * 2;
    for (int pageIndex = 0; pageIndex < pages.length; pageIndex++) {
      final page = pages[pageIndex];
      final fitted = PageLayoutCalculator.fittedPageSize(
        pageSize: page.size,
        viewportSize: viewportSize,
        axis: scrollAxis,
      );
      final extent = scrollAxis == Axis.vertical ? fitted.height : fitted.width;
      final endOfPage = cursor + extent;

      final isFocused = page.quill.focusNode.hasFocus;
      final isInViewport = scrollAxis == Axis.vertical
          ? boundingBox.bottom >= cursor && boundingBox.top <= endOfPage
          : boundingBox.right >= cursor && boundingBox.left <= endOfPage;
      final shouldRender = isFocused || isInViewport;

      page.isRendered = shouldRender;
      final child = shouldRender
          ? pageBuilder(context, pageIndex)
          : placeholderPageBuilder(context, pageIndex);
      children.add(
        scrollAxis == Axis.vertical
            ? child
            : SizedBox(
                width: fitted.width,
                height: fitted.height,
                child: child,
              ),
      );

      children.add(const SizedBox.square(dimension: Editor.gapBetweenPages));

      cursor = endOfPage + Editor.gapBetweenPages;
    }

    if (onAppendPage != null) {
      final colorScheme = ColorScheme.of(context);
      children.add(
        Padding(
          padding: const .symmetric(vertical: 8, horizontal: 16),
          child: SizedBox(
            width: scrollAxis == Axis.vertical
                ? min(containerWidth - 32, 420)
                : 120,
            height: scrollAxis == Axis.vertical
                ? 56
                : min(containerHeight - 64, 240),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                side: BorderSide(
                  color: colorScheme.primary.withValues(alpha: 0.45),
                  width: 1.5,
                ),
              ),
              onPressed: onAppendPage,
              icon: const Icon(Icons.add_circle_outline),
              label: Text(
                scrollAxis == Axis.vertical ? '新建一页' : '新建',
                textAlign: .center,
              ),
            ),
          ),
        ),
      );
    }

    children.add(const SizedBox.square(dimension: Editor.gapBetweenPages));
    return scrollAxis == Axis.vertical
        ? Column(children: children)
        : Row(crossAxisAlignment: CrossAxisAlignment.center, children: children);
  }
}

@visibleForTesting
class CanvasTransformCache {
  static const _maxCacheSize = 5;
  static final _cache = LinkedList<CanvasTransformCacheItem>();

  new _();

  static void add(
    String filePath,
    Matrix4 transform, {
    Axis axis = Axis.vertical,
  }) {
    remove(filePath);
    _cache.add(CanvasTransformCacheItem(filePath, transform, axis: axis));

    if (_cache.length > _maxCacheSize) {
      _cache.first.unlink();
    }
  }

  static void remove(String filePath) {
    for (final entry in _cache) {
      if (entry.filePath != filePath) continue;
      entry.unlink();
      break;
    }
  }

  static CanvasTransformCacheItem? get(String filePath) {
    try {
      return _cache.firstWhere((item) => item.filePath == filePath);
    } on StateError {
      return null;
    }
  }

  @visibleForTesting
  static void clear() {
    _cache.clear();
  }
}

@visibleForTesting
base class CanvasTransformCacheItem
    extends LinkedListEntry<CanvasTransformCacheItem> {
  final String filePath;
  final Matrix4 transform;
  final Axis axis;

  new(this.filePath, this.transform, {this.axis = Axis.vertical});
}

double _inverseLerp(num value, {required num min, required num max}) {
  assert(max >= min, 'Max ($max) must be >= min ($min)');
  assert(
    value >= min && value <= max,
    'Value ($value) must be between $min and $max',
  );
  return (value - min) / (max - min);
}
