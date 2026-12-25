import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/toolbar_bubble.dart';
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
    return ToolbarBubble.show(
      context: context,
      anchorContext: anchorContext,
      maxWidth: 276,
      estimatedHeight: 162,
      contentPadding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      builder: (_) => EraserModal(onEraserChanged: onEraserChanged),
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

    return Column(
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
        SwitchListTile.adaptive(
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: stows.eraserSpeedScaling.value,
          title: const Text('速度感应放大（越快越大）'),
          onChanged: (v) => setState(() {
            stows.eraserSpeedScaling.value = v;
          }),
        ),
      ],
    );
  }
}
