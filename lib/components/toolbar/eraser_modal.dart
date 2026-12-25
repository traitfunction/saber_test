import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/eraser.dart';

/// Floating bubble popover for choosing eraser mode (partial vs whole-stroke)
/// and adjusting eraser size with a live circular preview without shifting the canvas.
class EraserModal extends StatefulWidget {
  const new({super.key, required this.onEraserChanged});

  final void Function(Eraser eraser) onEraserChanged;

  /// Shows a compact floating bubble anchored next to [anchorContext].
  static Future<void> showBubble({
    required BuildContext context,
    required BuildContext anchorContext,
    required void Function(Eraser eraser) onEraserChanged,
  }) {
    final renderBox = anchorContext.findRenderObject() as RenderBox?;
    final anchorRect = renderBox != null && renderBox.hasSize
        ? renderBox.localToGlobal(Offset.zero) & renderBox.size
        : Rect.fromCenter(
            center: MediaQuery.sizeOf(context).center(Offset.zero),
            width: 40,
            height: 40,
          );

    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭橡皮设置',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 140),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        final screen = MediaQuery.sizeOf(dialogContext);
        final padding = MediaQuery.paddingOf(dialogContext);
        const bubbleWidth = 268.0;
        const bubbleHeight = 118.0;

        // Place above bottom toolbar, below top toolbar, or beside vertical toolbar.
        double left = anchorRect.center.dx - bubbleWidth / 2;
        left = left.clamp(
          padding.left + 12.0,
          max(padding.left + 12.0, screen.width - padding.right - bubbleWidth - 12.0),
        );

        final spaceAbove = anchorRect.top - padding.top;
        double top;
        if (spaceAbove >= bubbleHeight + 16) {
          top = anchorRect.top - bubbleHeight - 10;
        } else {
          top = anchorRect.bottom + 10;
        }
        top = top.clamp(
          padding.top + 12.0,
          max(padding.top + 12.0, screen.height - padding.bottom - bubbleHeight - 12.0),
        );

        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              width: bubbleWidth,
              child: Material(
                elevation: 8,
                borderRadius: BorderRadius.circular(20),
                color: ColorScheme.of(dialogContext).surfaceContainerHigh,
                surfaceTintColor: ColorScheme.of(dialogContext).surfaceTint,
                child: EraserModal(onEraserChanged: onEraserChanged),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  @override
  State<EraserModal> createState() => _EraserModalState();
}

class _EraserModalState extends State<EraserModal> {
  void _apply() {
    widget.onEraserChanged(Eraser(size: stows.eraserSize.value));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final partial = stows.eraserPartialMode.value;
    final size = stows.eraserSize.value.clamp(4.0, 60.0);
    final previewDiameter = size.clamp(8.0, 34.0);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SegmentedButton<bool>(
            style: SegmentedButton.styleFrom(
              visualDensity: VisualDensity.compact,
            ),
            segments: const [
              ButtonSegment(
                value: true,
                label: Text('局部擦除'),
                icon: Icon(Icons.auto_fix_normal, size: 16),
              ),
              ButtonSegment(
                value: false,
                label: Text('整条线'),
                icon: Icon(Icons.delete_sweep_outlined, size: 16),
              ),
            ],
            selected: {partial},
            onSelectionChanged: (selection) => setState(() {
              stows.eraserPartialMode.value = selection.first;
              _apply();
            }),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              SizedBox(
                width: 36,
                height: 36,
                child: Center(
                  child: Container(
                    width: previewDiameter,
                    height: previewDiameter,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: colorScheme.primary,
                        width: 1.5,
                      ),
                      color: colorScheme.primary.withValues(alpha: 0.14),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Slider(
                  value: size,
                  min: 4,
                  max: 60,
                  divisions: 28,
                  onChanged: (v) => setState(() {
                    stows.eraserSize.value = v;
                    _apply();
                  }),
                ),
              ),
              SizedBox(
                width: 26,
                child: Text(
                  '${size.round()}',
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
