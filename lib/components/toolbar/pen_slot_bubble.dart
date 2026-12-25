import 'package:material_ui/material_ui.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/pen_slot.dart';
import 'package:sbn/tool_id.dart';

/// Floating bubble content for independently configuring a [PenSlot]'s tool
/// type, color, stroke size, and pressure sensitivity.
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
    0xFF5F6368, // Dark Gray
    0xFFD93025, // Red
    0xFFE37400, // Orange
    0xFF188038, // Green
    0xFF1A73E8, // Blue
    0xFF7B1FA2, // Purple
    0xFFFFEB3B, // Highlight Yellow
    0xFF80DEEA, // Highlight Cyan
    0xFFF48FB1, // Highlight Pink
  ];

  static const _supportedTools = <(ToolId id, String label)>[
    (ToolId.fountainPen, '钢笔'),
    (ToolId.ballpointPen, '圆珠笔'),
    (ToolId.shapePen, '图形笔'),
    (ToolId.highlighter, '荧光笔'),
    (ToolId.pencil, '铅笔'),
  ];

  void _emit() => widget.onChanged(widget.slot);

  @override
  Widget build(BuildContext context) {
    final slot = widget.slot;
    final isHighlighter = slot.toolId == ToolId.highlighter;
    final minSize = isHighlighter ? 10.0 : 1.0;
    final maxSize = isHighlighter ? 80.0 : 25.0;
    final clampedSize = slot.size.clamp(minSize, maxSize);
    final previewDiameter = (clampedSize * (isHighlighter ? 0.5 : 1.4)).clamp(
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
            for (final item in _supportedTools)
              ChoiceChip(
                label: Text(item.$2),
                visualDensity: VisualDensity.compact,
                selected: slot.toolId == item.$1,
                onSelected: (_) => setState(() {
                  slot.toolId = item.$1;
                  if (item.$1 == ToolId.highlighter) {
                    slot.size = slot.size.clamp(12.0, 80.0);
                    slot.pressureEnabled = false;
                    slot.colorValue = Color(
                      slot.colorValue,
                    ).withAlpha(Highlighter.alpha).toARGB32();
                  } else {
                    slot.size = slot.size.clamp(1.0, 25.0);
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
                      width: 28,
                      height: 28,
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
                divisions: isHighlighter ? 35 : 24,
                onChanged: (v) => setState(() {
                  slot.size = v;
                  _emit();
                }),
              ),
            ),
            SizedBox(
              width: 28,
              child: Text(
                clampedSize.toStringAsFixed(clampedSize < 10 ? 1 : 0),
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
        Row(
          children: [
            if (!isHighlighter)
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
