import 'package:material_ui/material_ui.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/eraser.dart';

/// Quick toolbar popup for choosing eraser mode (partial vs whole-stroke)
/// and adjusting eraser size with a live circular preview.
class EraserModal extends StatefulWidget {
  const new({super.key, required this.onEraserChanged});

  final void Function(Eraser eraser) onEraserChanged;

  @override
  State<EraserModal> createState() => _EraserModalState();
}

class _EraserModalState extends State<EraserModal> {
  void _apply() {
    widget.onEraserChanged(Eraser(size: stows.eraserSize.value));
  }

  @override
  Widget build(BuildContext context) {
    final isVertical =
        stows.editorToolbarAlignment.value == AxisDirection.left ||
        stows.editorToolbarAlignment.value == AxisDirection.right;
    final colorScheme = ColorScheme.of(context);
    final partial = stows.eraserPartialMode.value;
    final size = stows.eraserSize.value.clamp(4.0, 60.0);

    final previewDiameter = size.clamp(8.0, 36.0);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Flex(
        direction: isVertical ? Axis.vertical : Axis.horizontal,
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 8,
        children: [
          SegmentedButton<bool>(
            style: SegmentedButton.styleFrom(
              visualDensity: VisualDensity.compact,
            ),
            segments: const [
              ButtonSegment(
                value: true,
                label: Text('局部'),
                icon: Icon(Icons.auto_fix_normal, size: 16),
              ),
              ButtonSegment(
                value: false,
                label: Text('整线'),
                icon: Icon(Icons.delete_sweep_outlined, size: 16),
              ),
            ],
            selected: {partial},
            onSelectionChanged: (selection) => setState(() {
              stows.eraserPartialMode.value = selection.first;
              _apply();
            }),
          ),
          SizedBox(
            width: 38,
            height: 38,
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
          SizedBox(
            width: isVertical ? 40 : 150,
            height: isVertical ? 140 : 36,
            child: isVertical
                ? RotatedBox(
                    quarterTurns: 3,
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
                  )
                : Slider(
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
          Text(
            '${size.round()}',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
