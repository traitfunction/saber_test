import 'dart:math';

import 'package:material_ui/material_ui.dart';

enum RegionCaptureAction { copy, save, insert, cancel }

/// Translucent full-screen overlay that lets the user drag out a rectangular
/// region on the current page and choose copy / save / insert as image.
class RegionCaptureOverlay extends StatefulWidget {
  const new({
    super.key,
    required this.onCapture,
    required this.onCancel,
  });

  /// Called with the normalized selection rect in screen coordinates (global).
  final Future<void> Function(Rect globalRect, RegionCaptureAction action)
  onCapture;
  final VoidCallback onCancel;

  @override
  State<RegionCaptureOverlay> createState() => _RegionCaptureOverlayState();
}

class _RegionCaptureOverlayState extends State<RegionCaptureOverlay> {
  Offset? _start;
  Offset? _end;
  var _busy = false;

  Rect? get _selectionRect {
    if (_start == null || _end == null) return null;
    final left = min(_start!.dx, _end!.dx);
    final top = min(_start!.dy, _end!.dy);
    final right = max(_start!.dx, _end!.dx);
    final bottom = max(_start!.dy, _end!.dy);
    if (right - left < 12 || bottom - top < 12) return null;
    return Rect.fromLTRB(left, top, right, bottom);
  }

  Future<void> _trigger(RegionCaptureAction action) async {
    final rect = _selectionRect;
    if (rect == null || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.onCapture(rect, action);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rect = _selectionRect;
    final colorScheme = ColorScheme.of(context);
    final screen = MediaQuery.sizeOf(context);

    return Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (details) {
          if (_busy) return;
          setState(() {
            _start = details.localPosition;
            _end = details.localPosition;
          });
        },
        onPanUpdate: (details) {
          if (_busy) return;
          setState(() => _end = details.localPosition);
        },
        child: Stack(
          children: [
            CustomPaint(
              size: Size.infinite,
              painter: _CaptureMaskPainter(
                selection: rect,
                borderColor: colorScheme.primary,
              ),
            ),
            if (rect == null)
              Positioned(
                top: 20,
                left: 0,
                right: 0,
                child: Center(
                  child: Material(
                    elevation: 6,
                    borderRadius: BorderRadius.circular(20),
                    color: colorScheme.surfaceContainerHigh,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.crop_free, size: 18),
                          const SizedBox(width: 8),
                          const Text('拖动框选要截取的区域'),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: widget.onCancel,
                            child: const Text('取消'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (rect != null)
              Positioned(
                left: rect.left.clamp(
                  12.0,
                  max(12.0, screen.width - 312.0),
                ),
                top: (rect.bottom + 12 + 52 < screen.height)
                    ? rect.bottom + 12
                    : max(16.0, rect.top - 60),
                child: Material(
                  elevation: 8,
                  borderRadius: BorderRadius.circular(24),
                  color: colorScheme.surfaceContainerHigh,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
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
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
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
                                    _trigger(RegionCaptureAction.insert),
                                icon: const Icon(
                                  Icons.add_photo_alternate_outlined,
                                  size: 16,
                                ),
                                label: const Text('贴入'),
                              ),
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
          ],
        ),
      ),
    );
  }
}

class _CaptureMaskPainter extends CustomPainter {
  _CaptureMaskPainter({required this.selection, required this.borderColor});

  final Rect? selection;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    final maskPaint = Paint()..color = Colors.black.withValues(alpha: 0.35);

    if (selection == null) {
      canvas.drawRect(full, maskPaint);
      return;
    }

    final path = Path()
      ..addRect(full)
      ..addRect(selection!)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(path, maskPaint);

    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawRect(selection!, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _CaptureMaskPainter oldDelegate) =>
      oldDelegate.selection != selection ||
      oldDelegate.borderColor != borderColor;
}
