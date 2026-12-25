import 'package:material_ui/material_ui.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/pen_slot.dart';

/// Floating bubble content for independently configuring a [PenSlot]'s brush
/// style, color, stroke size, and pressure sensitivity right inside its bubble.
class PenSlotBubble extends StatefulWidget {
  const new({
    super.key,
    required this.slot,
    required this.canDelete,
    required this.onChanged,
    required this.onDelete,
  });

  final PenSlot slot;
  final bool canDelete;
  final void Function(PenSlot updated) onChanged;
  final VoidCallback onDelete;

  @override
  State<PenSlotBubble> createState() => _PenSlotBubbleState();
}

class _PenSlotBubbleState extends State<PenSlotBubble> {
  static const _presetColors = <int>[
    0xFF1A1A1A, // Black
    0xFF3C4043, // Charcoal
    0xFF757575, // Gray
    0xFFD93025, // Red
    0xFFE91E63, // Pink
    0xFFE37400, // Orange
    0xFFFFEB3B, // Yellow
    0xFF188038, // Green
    0xFF009688, // Teal
    0xFF1A73E8, // Blue
    0xFF3F51B5, // Indigo
    0xFF7B1FA2, // Purple
  ];

  void _emit() => widget.onChanged(widget.slot);

  @override
  Widget build(BuildContext context) {
    final slot = widget.slot;
    final isHighlighter = slot.brush.isHighlighter;
    final minSize = isHighlighter ? 10.0 : 1.0;
    final maxSize = isHighlighter ? 80.0 : 28.0;
    final clampedSize = slot.size.clamp(minSize, maxSize);
    final previewDiameter = (clampedSize * (isHighlighter ? 0.45 : 1.35)).clamp(
      6.0,
      28.0,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final brush in PenBrushPreset.values)
              ChoiceChip(
                avatar: Icon(brush.icon, size: 15),
                label: Text(brush.label),
                visualDensity: VisualDensity.compact,
                selected: slot.brush == brush,
                onSelected: (_) => setState(() {
                  slot.brush = brush;
                  if (brush.isHighlighter) {
                    slot.size = slot.size.clamp(16.0, 80.0);
                    slot.pressureEnabled = false;
                    slot.colorValue = Color(
                      slot.colorValue,
                    ).withAlpha(Highlighter.alpha).toARGB32();
                  } else if (brush == PenBrushPreset.fineLiner) {
                    slot.size = slot.size.clamp(1.0, 4.0);
                    slot.pressureEnabled = false;
                    slot.colorValue = Color(
                      slot.colorValue,
                    ).withAlpha(0xFF).toARGB32();
                  } else if (brush == PenBrushPreset.brush) {
                    slot.size = slot.size.clamp(3.0, 28.0);
                    slot.pressureEnabled = true;
                    slot.colorValue = Color(
                      slot.colorValue,
                    ).withAlpha(0xFF).toARGB32();
                  } else {
                    slot.size = slot.size.clamp(1.0, 28.0);
                    slot.colorValue = Color(
                      slot.colorValue,
                    ).withAlpha(0xFF).toARGB32();
                  }
                  _emit();
                }),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final rawColor in _presetColors)
              Builder(
                builder: (context) {
                  final effective = isHighlighter
                      ? Color(rawColor).withAlpha(Highlighter.alpha)
                      : Color(rawColor).withAlpha(0xFF);
                  final selected =
                      Color(slot.colorValue).withAlpha(0xFF).toARGB32() ==
                      Color(rawColor).withAlpha(0xFF).toARGB32();
                  return InkWell(
                    onTap: () => setState(() {
                      slot.colorValue = effective.toARGB32();
                      _emit();
                    }),
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: Color(rawColor).withAlpha(0xFF),
                        shape: BoxShape.circle,
                        border: selected
                            ? Border.all(
                                color: ColorScheme.of(context).onSurface,
                                width: 2.5,
                              )
                            : Border.all(color: Colors.black12),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            SizedBox(
              width: 32,
              height: 32,
              child: Center(
                child: Container(
                  width: previewDiameter,
                  height: previewDiameter,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(slot.colorValue),
                    border: Border.all(color: Colors.black26),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Slider(
                value: clampedSize,
                min: minSize,
                max: maxSize,
                divisions: isHighlighter ? 35 : 27,
                onChanged: (v) => setState(() {
                  slot.size = v;
                  _emit();
                }),
              ),
            ),
            SizedBox(
              width: 30,
              child: Text(
                clampedSize.toStringAsFixed(clampedSize < 10 ? 1 : 0),
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
        Row(
          children: [
            if (!isHighlighter && slot.brush != PenBrushPreset.fineLiner)
              Expanded(
                child: CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: slot.pressureEnabled,
                  title: const Text('压感粗细'),
                  controlAffinity: ListTileControlAffinity.leading,
                  onChanged: (v) => setState(() {
                    slot.pressureEnabled = v ?? false;
                    _emit();
                  }),
                ),
              )
            else
              const Spacer(),
            if (widget.canDelete)
              TextButton.icon(
                onPressed: widget.onDelete,
                icon: const Icon(Icons.delete_outline, size: 16),
                label: const Text('删除'),
              ),
          ],
        ),
      ],
    );
  }
}
