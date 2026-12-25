import 'dart:convert';

import 'package:flex_color_picker/flex_color_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/pen_slot.dart';

class _ColorPaletteGroup {
  const new(this.name, this.colors);

  final String name;
  final List<int> colors;
}

/// Floating bubble content for independently configuring a [PenSlot]'s brush
/// style, curated preset color palettes, saved custom colors, stroke size, and
/// pressure sensitivity.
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
  /// Curated academic & aesthetic note-taking palettes (Morandi / Mildliner / Classic).
  static const _presetPalettes = <_ColorPaletteGroup>[
    _ColorPaletteGroup('经典学术', [
      0xFF2B2D42, // Deep Slate Ink
      0xFF3E3A4F, // Soft Charcoal Plum
      0xFFC83E37, // Vermilion Red
      0xFF8B4D5D, // Dusty Berry
      0xFFB5651D, // Caramel Amber
      0xFF2E6F40, // Pine Green
      0xFF1A535C, // Deep Teal
      0xFF2B5EA7, // Cobalt Blue
    ]),
    _ColorPaletteGroup('莫兰迪', [
      0xFF4A4E69, // Smoke Indigo
      0xFF5C677D, // Slate Blue
      0xFF8DA9C4, // Mist Blue
      0xFF6C8F7E, // Morandi Sage
      0xFFC0C59C, // Soft Olive
      0xFF9A8C98, // Dusty Mauve
      0xFFC9ADA7, // Warm Clay
      0xFFD06067, // Terracotta Rose
    ]),
    _ColorPaletteGroup('斑马淡彩', [
      0xFFD9C7B4, // Mild Beige
      0xFFE1CDC8, // Mild Cream Rose
      0xFFDDB4BE, // Mild Dusty Pink
      0xFFF9C6D3, // Soft Blush
      0xFFF2E7B1, // Mild Cream Yellow
      0xFFD3C780, // Mimosa Yellow
      0xFFBACDD9, // Mild Mint Blue
      0xFFBFC7D5, // Mild Cool Gray
    ]),
  ];

  var _activePaletteIndex = 0;
  late List<int> _customColors = _loadCustomColors();

  List<int> _loadCustomColors() {
    final raw = stows.customPenColorsJson.value;
    if (raw.trim().isEmpty) return <int>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <int>[];
      return decoded.whereType<num>().map((e) => e.toInt()).toList();
    } catch (_) {
      return <int>[];
    }
  }

  void _saveCustomColors() {
    stows.customPenColorsJson.value = jsonEncode(_customColors);
  }

  void _emit() => widget.onChanged(widget.slot);

  void _selectColor(int rawColor, {required bool isHighlighter}) {
    setState(() {
      widget.slot.colorValue = isHighlighter
          ? Color(rawColor).withAlpha(Highlighter.alpha).toARGB32()
          : Color(rawColor).withAlpha(0xFF).toARGB32();
      _emit();
    });
  }

  Future<void> _openCustomColorPicker({required bool isHighlighter}) async {
    var picked = Color(widget.slot.colorValue).withAlpha(0xFF);
    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('自定义颜色'),
        content: SingleChildScrollView(
          child: ColorPicker(
            color: picked,
            onColorChanged: (color) => picked = color,
            pickersEnabled: const <ColorPickerType, bool>{
              ColorPickerType.wheel: true,
              ColorPickerType.primary: true,
              ColorPickerType.accent: false,
            },
            showColorCode: true,
            colorCodeHasColor: true,
            width: 32,
            height: 32,
            borderRadius: 16,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('保存并选用'),
          ),
        ],
      ),
    );

    if (save != true || !mounted) return;
    final opaque = picked.withAlpha(0xFF).toARGB32();
    setState(() {
      _customColors.remove(opaque);
      _customColors.insert(0, opaque);
      if (_customColors.length > 16) {
        _customColors = _customColors.sublist(0, 16);
      }
      _saveCustomColors();
    });
    _selectColor(opaque, isHighlighter: isHighlighter);
  }

  @override
  Widget build(BuildContext context) {
    final slot = widget.slot;
    final colorScheme = ColorScheme.of(context);
    final isHighlighter = slot.brush.isHighlighter;
    final minSize = isHighlighter ? 10.0 : 1.0;
    final maxSize = isHighlighter ? 80.0 : 28.0;
    final clampedSize = slot.size.clamp(minSize, maxSize);
    final previewDiameter = (clampedSize * (isHighlighter ? 0.45 : 1.35)).clamp(
      6.0,
      28.0,
    );
    final palette = _presetPalettes[_activePaletteIndex];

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
        // Curated preset palettes (separate from saved custom colors).
        Row(
          children: [
            Text(
              '预设色盘',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (int i = 0; i < _presetPalettes.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(_presetPalettes[i].name),
                          visualDensity: VisualDensity.compact,
                          selected: _activePaletteIndex == i,
                          onSelected: (_) =>
                              setState(() => _activePaletteIndex = i),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final rawColor in palette.colors)
              _buildColorDot(
                rawColor,
                selected:
                    Color(slot.colorValue).withAlpha(0xFF).toARGB32() ==
                    Color(rawColor).withAlpha(0xFF).toARGB32(),
                onTap: () => _selectColor(rawColor, isHighlighter: isHighlighter),
              ),
          ],
        ),
        const SizedBox(height: 10),
        // Saved custom colors section (long-press any dot to remove).
        Row(
          children: [
            Text(
              '自定义颜色',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            if (_customColors.isNotEmpty) ...[
              const SizedBox(width: 6),
              Text(
                '长按可删',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.65),
                  fontSize: 10,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            InkWell(
              onTap: () => _openCustomColorPicker(isHighlighter: isHighlighter),
              borderRadius: BorderRadius.circular(16),
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: colorScheme.primary, width: 1.5),
                  color: colorScheme.primaryContainer.withValues(alpha: 0.45),
                ),
                child: Icon(Icons.add, size: 16, color: colorScheme.primary),
              ),
            ),
            for (final rawColor in _customColors)
              _buildColorDot(
                rawColor,
                selected:
                    Color(slot.colorValue).withAlpha(0xFF).toARGB32() ==
                    Color(rawColor).withAlpha(0xFF).toARGB32(),
                onTap: () => _selectColor(rawColor, isHighlighter: isHighlighter),
                onLongPress: () => setState(() {
                  _customColors.remove(rawColor);
                  _saveCustomColors();
                }),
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

  Widget _buildColorDot(
    int rawColor, {
    required bool selected,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
  }) {
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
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
  }
}
