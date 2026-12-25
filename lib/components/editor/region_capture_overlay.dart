import 'dart:math';

import 'package:material_ui/material_ui.dart';

enum RegionCaptureAction { copy, save, insert, share, cancel }

enum RegionCaptureMode { rect, lasso, fullPage }

class RegionCaptureSelection {
  const new({
    required this.mode,
    required this.globalRect,
    this.globalLassoPoints = const [],
  });

  final RegionCaptureMode mode;
  final Rect globalRect;
  final List<Offset> globalLassoPoints;
}

/// Translucent full-screen overlay supporting rectangle selection, freehand
/// lasso circle selection, and one-tap full-page capture.
class RegionCaptureOverlay extends StatefulWidget {
  const new({
    super.key,
    required this.onCapture,
    required this.onCancel,
  });

  final Future<void> Function(
    RegionCaptureSelection selection,
    RegionCaptureAction action,
  )
  onCapture;
  final VoidCallback onCancel;

  @override
  State<RegionCaptureOverlay> createState() => _RegionCaptureOverlayState();
}

class _RegionCaptureOverlayState extends State<RegionCaptureOverlay> {
  final _overlayKey = GlobalKey();
  var _mode = RegionCaptureMode.rect;
  Offset? _start;
  Offset? _end;
  final _lassoPoints = <Offset>[];
  var _hasLassoSelection = false;
  var _busy = false;

  Rect? get _localRect {
    if (_mode == RegionCaptureMode.fullPage) {
      final box = _overlayKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return null;
      return Offset.zero & box.size;
    }
    if (_mode == RegionCaptureMode.lasso) {
      if (!_hasLassoSelection || _lassoPoints.length < 3) return null;
      double minX = double.infinity, minY = double.infinity;
      double maxX = -double.infinity, maxY = -double.infinity;
      for (final p in _lassoPoints) {
        if (p.dx < minX) minX = p.dx;
        if (p.dy < minY) minY = p.dy;
        if (p.dx > maxX) maxX = p.dx;
        if (p.dy > maxY) maxY = p.dy;
      }
      if (maxX - minX < 10 || maxY - minY < 10) return null;
      return Rect.fromLTRB(minX, minY, maxX, maxY);
    }
    if (_start == null || _end == null) return null;
    final left = min(_start!.dx, _end!.dx);
    final top = min(_start!.dy, _end!.dy);
    final right = max(_start!.dx, _end!.dx);
    final bottom = max(_start!.dy, _end!.dy);
    if (right - left < 12 || bottom - top < 12) return null;
    return Rect.fromLTRB(left, top, right, bottom);
  }

  void _clearSelection() {
    _start = null;
    _end = null;
    _lassoPoints.clear();
    _hasLassoSelection = false;
  }

  Future<void> _trigger(RegionCaptureAction action) async {
    final localRect = _localRect;
    if (localRect == null || _busy) return;
    final box = _overlayKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;

    final globalRect = Rect.fromPoints(
      box.localToGlobal(localRect.topLeft),
      box.localToGlobal(localRect.bottomRight),
    );
    final globalLasso = _mode == RegionCaptureMode.lasso
        ? _lassoPoints.map(box.localToGlobal).toList()
        : const <Offset>[];

    setState(() => _busy = true);
    try {
      await widget.onCapture(
        RegionCaptureSelection(
          mode: _mode,
          globalRect: globalRect,
          globalLassoPoints: globalLasso,
        ),
        action,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rect = _localRect;
    final colorScheme = ColorScheme.of(context);
    final screen = MediaQuery.sizeOf(context);
    final showActions = rect != null || _mode == RegionCaptureMode.fullPage;

    return Positioned.fill(
      key: _overlayKey,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (details) {
          if (_busy || _mode == RegionCaptureMode.fullPage) return;
          setState(() {
            if (_mode == RegionCaptureMode.lasso) {
              _lassoPoints
                ..clear()
                ..add(details.localPosition);
              _hasLassoSelection = false;
            } else {
              _start = details.localPosition;
              _end = details.localPosition;
            }
          });
        },
        onPanUpdate: (details) {
          if (_busy || _mode == RegionCaptureMode.fullPage) return;
          setState(() {
            if (_mode == RegionCaptureMode.lasso) {
              _lassoPoints.add(details.localPosition);
            } else {
              _end = details.localPosition;
            }
          });
        },
        onPanEnd: (_) {
          if (_mode == RegionCaptureMode.lasso && _lassoPoints.length >= 3) {
            setState(() => _hasLassoSelection = true);
          }
        },
        child: Stack(
          children: [
            CustomPaint(
              size: Size.infinite,
              painter: _CaptureMaskPainter(
                mode: _mode,
                rect: rect,
                lassoPoints: _lassoPoints,
                borderColor: colorScheme.primary,
              ),
            ),
            Positioned(
              top: 14,
              left: 0,
              right: 0,
              child: Center(
                child: Material(
                  elevation: 6,
                  borderRadius: BorderRadius.circular(24),
                  color: colorScheme.surfaceContainerHigh,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SegmentedButton<RegionCaptureMode>(
                          style: SegmentedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          segments: const [
                            ButtonSegment(
                              value: RegionCaptureMode.rect,
                              label: Text('矩形'),
                              icon: Icon(Icons.crop_square, size: 15),
                            ),
                            ButtonSegment(
                              value: RegionCaptureMode.lasso,
                              label: Text('自由圈'),
                              icon: Icon(Icons.gesture, size: 15),
                            ),
                            ButtonSegment(
                              value: RegionCaptureMode.fullPage,
                              label: Text('整页'),
                              icon: Icon(Icons.fullscreen, size: 15),
                            ),
                          ],
                          selected: {_mode},
                          onSelectionChanged: (sel) => setState(() {
                            _mode = sel.first;
                            _clearSelection();
                          }),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: '取消',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: widget.onCancel,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (showActions)
              Positioned(
                left: _mode == RegionCaptureMode.fullPage
                    ? max(12.0, (screen.width - 360.0) / 2)
                    : (rect?.left ?? 16).clamp(
                        12.0,
                        max(12.0, screen.width - 368.0),
                      ),
                bottom: _mode == RegionCaptureMode.fullPage ? 96 : null,
                top: _mode == RegionCaptureMode.fullPage
                    ? null
                    : ((rect!.bottom + 12 + 52 < screen.height)
                          ? rect.bottom + 12
                          : max(70.0, rect.top - 60)),
                child: Material(
                  elevation: 8,
                  borderRadius: BorderRadius.circular(24),
                  color: colorScheme.surfaceContainerHigh,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: _busy
                        ? const Padding(
                            padding: EdgeInsets.all(8),
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TextButton.icon(
                                  onPressed: () =>
                                      _trigger(RegionCaptureAction.insert),
                                  icon: const Icon(
                                    Icons.add_photo_alternate_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('贴入'),
                                ),
                                TextButton.icon(
                                  onPressed: () =>
                                      _trigger(RegionCaptureAction.copy),
                                  icon: const Icon(Icons.copy, size: 16),
                                  label: const Text('复制'),
                                ),
                                TextButton.icon(
                                  onPressed: () =>
                                      _trigger(RegionCaptureAction.save),
                                  icon: const Icon(Icons.download, size: 16),
                                  label: const Text('保存'),
                                ),
                                TextButton.icon(
                                  onPressed: () =>
                                      _trigger(RegionCaptureAction.share),
                                  icon: const Icon(Icons.share, size: 16),
                                  label: const Text('分享'),
                                ),
                                if (_mode != RegionCaptureMode.fullPage)
                                  IconButton(
                                    tooltip: '重选',
                                    icon: const Icon(Icons.refresh, size: 18),
                                    onPressed: () =>
                                        setState(_clearSelection),
                                  ),
                              ],
                            ),
                          ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CaptureMaskPainter extends CustomPainter {
  new({
    required this.mode,
    required this.rect,
    required this.lassoPoints,
    required this.borderColor,
  });

  final RegionCaptureMode mode;
  final Rect? rect;
  final List<Offset> lassoPoints;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    if (mode == RegionCaptureMode.fullPage) return;

    final maskPaint = Paint()..color = Colors.black.withValues(alpha: 0.35);
    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;

    if (mode == RegionCaptureMode.lasso && lassoPoints.length >= 2) {
      final lassoPath = Path()..addPolygon(lassoPoints, true);
      final maskPath = Path()
        ..addRect(full)
        ..addPath(lassoPath, Offset.zero)
        ..fillType = PathFillType.evenOdd;
      canvas.drawPath(maskPath, maskPaint);
      canvas.drawPath(lassoPath, borderPaint);
      return;
    }

    if (rect == null) {
      canvas.drawRect(full, maskPaint);
      return;
    }

    final path = Path()
      ..addRect(full)
      ..addRect(rect!)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(path, maskPaint);
    canvas.drawRect(rect!, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _CaptureMaskPainter oldDelegate) => true;
}
