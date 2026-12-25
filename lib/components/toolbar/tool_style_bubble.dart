import 'dart:convert';

import 'package:flex_color_picker/flex_color_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/editor/custom_shape_template_dialog.dart';
import 'package:saber/components/editor/saber_pack_dialog.dart';
import 'package:saber/components/toolbar/reorder_items_dialog.dart';
import 'package:saber/data/editor/saber_pack.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/laser_pointer.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pencil.dart';
import 'package:saber/data/tools/shape_pen.dart';
import 'package:saber/data/tools/smart_shape_recognizer.dart';

enum ToolBubbleKind { pen, pencil, highlighter, laser, shape }

class _PaletteGroup {
  const new(this.name, this.colors);

  final String name;
  final List<int> colors;
}

class _StylePreset {
  const new({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.apply,
  });

  final String label;
  final IconData icon;
  final bool Function() isSelected;
  final VoidCallback apply;
}

/// Dedicated floating style bubble for each writing tool on the toolbar:
/// - 钢笔: 钢笔 / 圆珠笔 / 秀丽笔 / 细线笔 / 图形笔
/// - 铅笔: HB 素描 / 2B 浓黑 / 自动铅 / 木炭笔
/// - 荧光笔: 窄行 / 经典平头 / 宽幅涂块 / 柔和淡彩
/// - 激光笔: 颜色 + 粗细
///
/// Every tool keeps its own independent color, size, and style, with curated
/// academic / Morandi / Mildliner palettes separate from saved custom colors.
class ToolStyleBubble extends StatefulWidget {
  const new({
    super.key,
    required this.kind,
    required this.onPenChanged,
    required this.onUiUpdated,
    this.onClearLaser,
  });

  final ToolBubbleKind kind;
  final void Function(Pen pen) onPenChanged;
  final VoidCallback onUiUpdated;
  final VoidCallback? onClearLaser;

  @override
  State<ToolStyleBubble> createState() => _ToolStyleBubbleState();
}

class _ToolStyleBubbleState extends State<ToolStyleBubble> {
  static const _palettes = <_PaletteGroup>[
    _PaletteGroup('经典学术', [
      0xFF2B2D42, // 深海墨黑
      0xFF3E3A4F, // 柔梅炭灰
      0xFFC83E37, // 朱砂红
      0xFF8B4D5D, // 莫兰迪玫
      0xFFB5651D, // 焦糖棕
      0xFF2E6F40, // 松林绿
      0xFF1A535C, // 青黛蓝
      0xFF2B5EA7, // 群青蓝
    ]),
    _PaletteGroup('莫兰迪', [
      0xFF4A4E69, // 烟紫灰
      0xFF5C677D, // 岩蓝
      0xFF8DA9C4, // 雾蓝
      0xFF6C8F7E, // 鼠尾草绿
      0xFFC0C59C, // 橄榄绿
      0xFF9A8C98, // 雾霾藕
      0xFFC9ADA7, // 奶咖灰
      0xFFD06067, // 陶土粉
    ]),
    _PaletteGroup('斑马淡彩', [
      0xFFD9C7B4, // 暖米
      0xFFE1CDC8, // 奶桃
      0xFFDDB4BE, // 烟粉
      0xFFF9C6D3, // 柔粉
      0xFFF2E7B1, // 柔黄
      0xFFD3C780, // 含羞草
      0xFFBACDD9, // 雾薄荷
      0xFFBFC7D5, // 冷灰蓝
    ]),
    _PaletteGroup('日系墨水', [
      0xFF1F2D3D, // 雾雨深墨
      0xFF284B7A, // 绀碧蓝
      0xFF3E78A8, // 露草蓝
      0xFF2F6B6B, // 孔雀青
      0xFF3B6E4C, // 竹林绿
      0xFF6B4C7A, // 紫式部
      0xFFB8434A, // 红叶绯
      0xFFC96A2B, // 夕烧橙
    ]),
    _PaletteGroup('复古咖啡', [
      0xFF2C221E, // 浓缩黑咖
      0xFF5C4033, // 烘焙胡桃
      0xFF8C6239, // 焦糖拿铁
      0xFFB68D65, // 燕麦驼
      0xFF6B705C, // 复古苔绿
      0xFF3D5A5B, // 墨绿松石
      0xFF8D4B43, // 铁锈砖红
      0xFFC08552, // 琥珀蜂蜜
    ]),
    _PaletteGroup('日系马克', [
      0xFFFDE68A, // 奶油柠檬
      0xFFFBCFE8, // 樱花淡粉
      0xFFFED7AA, // 蜜桃橘
      0xFFBBF7D0, // 薄荷苏打
      0xFFBAE6FD, // 晴空冰蓝
      0xFFDDD6FE, // 薰衣草雾
      0xFFE5E7EB, // 素净浅灰
      0xFFFECACA, // 柔雾珊瑚
    ]),
    _PaletteGroup('深色夜读', [
      0xFFECEFF4, // 雪霜白
      0xFF88C0D0, // 极光青
      0xFF81A1C1, // 冰川蓝
      0xFFA3BE8C, // 极地苔绿
      0xFFEBCB8B, // 暖砂黄
      0xFFD08770, // 晚霞橙
      0xFFBF616A, // 浆果红
      0xFFB48EAD, // 暮光紫
    ]),
  ];

  late List<_PaletteGroup> _orderedPalettes = _loadOrderedPalettes();
  late String _activePaletteName =
      widget.kind == ToolBubbleKind.highlighter ? '斑马淡彩' : _orderedPalettes.first.name;
  late List<int> _customColors = _loadCustomColors();
  String? _selectedPresetOverride;
  var _shapeOptionsExpanded = false;

  List<_PaletteGroup> _allPalettes() {
    final disabled = DisabledPackItems.load().palettes;
    final map = {for (final p in _palettes) p.name: p};
    for (final imported in SaberPack.decodePalettes(
      stows.importedPalettesJson.value,
    )) {
      if (disabled.contains(imported.name)) continue;
      map[imported.name] = _PaletteGroup(imported.name, imported.colors);
    }
    return map.values.toList();
  }

  List<_PaletteGroup> _loadOrderedPalettes() {
    final all = _allPalettes();
    final layout = parseOrderedLayout(
      stows.paletteOrderJson.value,
      all.map((p) => p.name).toList(),
    );
    final byName = {for (final p in all) p.name: p};
    return [for (final name in layout.order) byName[name]!];
  }

  void _savePaletteOrder() {
    stows.paletteOrderJson.value = encodeOrderedLayout(
      OrderedLayout(
        order: _orderedPalettes.map((p) => p.name).toList(),
        hidden: const {},
      ),
    );
  }

  Future<void> _openPaletteOrderDialog() async {
    final all = _allPalettes();
    final result = await showReorderItemsDialog(
      context: context,
      title: '调整预设色盘顺序',
      hintText: '拖动左侧手柄或点上下箭头即可调序',
      defaultOrder: all.map((p) => p.name).toList(),
      items: [
        for (final g in _orderedPalettes)
          ReorderableItemSpec(
            id: g.name,
            label: g.name,
            preview: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  for (final c in g.colors.take(6))
                    Container(
                      width: 12,
                      height: 12,
                      margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(c),
                        border: Border.all(color: Colors.black12, width: 0.6),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
    if (result == null || !mounted) return;
    final byName = {for (final p in all) p.name: p};
    setState(() {
      _orderedPalettes = [
        for (final name in result.order)
          if (byName.containsKey(name)) byName[name]!,
      ];
      _savePaletteOrder();
    });
  }

  List<_StylePreset> _applyStylePresetOrder(List<_StylePreset> rawPresets) {
    if (rawPresets.length < 2) return rawPresets;
    final defaultIds = rawPresets.map((p) => p.label).toList();
    String toolRaw = '';
    final allRaw = stows.stylePresetOrderJson.value;
    if (allRaw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(allRaw);
        if (decoded is Map && decoded[widget.kind.name] is List) {
          toolRaw = jsonEncode(decoded[widget.kind.name]);
        }
      } catch (_) {}
    }
    final layout = parseOrderedLayout(toolRaw, defaultIds);
    final byLabel = {for (final p in rawPresets) p.label: p};
    return [for (final label in layout.order) byLabel[label]!];
  }

  Future<void> _openStylePresetOrderDialog(
    List<_StylePreset> orderedPresets,
    List<_StylePreset> defaultPresets,
  ) async {
    final result = await showReorderItemsDialog(
      context: context,
      title: '调整笔刷预设顺序',
      hintText: '拖动调整该工具内笔刷先后顺序',
      defaultOrder: defaultPresets.map((p) => p.label).toList(),
      items: [
        for (final p in orderedPresets)
          ReorderableItemSpec(id: p.label, label: p.label, icon: p.icon),
      ],
    );
    if (result == null || !mounted) return;
    final map = <String, dynamic>{};
    final existing = stows.stylePresetOrderJson.value;
    if (existing.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(existing);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            map[entry.key.toString()] = entry.value;
          }
        }
      } catch (_) {}
    }
    map[widget.kind.name] = result.order;
    setState(() {
      stows.stylePresetOrderJson.value = jsonEncode(map);
    });
  }

  Future<void> _openCustomColorsOrderDialog() async {
    if (_customColors.length < 2) return;
    final result = await showReorderItemsDialog(
      context: context,
      title: '调整自定义颜色顺序',
      hintText: '拖动排序；关闭开关可移除对应颜色',
      allowHide: true,
      defaultOrder: [for (final c in _customColors) '$c'],
      items: [
        for (final c in _customColors)
          ReorderableItemSpec(
            id: '$c',
            label:
                '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
            preview: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Container(
                width: 44,
                height: 10,
                decoration: BoxDecoration(
                  color: Color(c).withAlpha(0xFF),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: Colors.black12, width: 0.6),
                ),
              ),
            ),
          ),
      ],
    );
    if (result == null || !mounted) return;
    setState(() {
      _customColors = [
        for (final id in result.order)
          if (!result.hidden.contains(id)) int.parse(id),
      ];
      _saveCustomColors();
    });
  }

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

  Color _currentColor() {
    switch (widget.kind) {
      case ToolBubbleKind.pen:
        return Pen.currentPen.color;
      case ToolBubbleKind.pencil:
        return Pencil.currentPencil.color;
      case ToolBubbleKind.highlighter:
        return Highlighter.currentHighlighter.color;
      case ToolBubbleKind.laser:
        return LaserPointer.currentLaserPointer.color;
      case ToolBubbleKind.shape:
        return ShapePen.currentShapePen.color;
    }
  }

  double _currentSize() {
    switch (widget.kind) {
      case ToolBubbleKind.pen:
        return Pen.currentPen.options.size;
      case ToolBubbleKind.pencil:
        return Pencil.currentPencil.options.size;
      case ToolBubbleKind.highlighter:
        return Highlighter.currentHighlighter.options.size;
      case ToolBubbleKind.laser:
        return stows.lastLaserSize.value;
      case ToolBubbleKind.shape:
        return ShapePen.currentShapePen.options.size;
    }
  }

  void _setColor(int rawArgb) {
    final opaque = Color(rawArgb).withAlpha(0xFF);
    setState(() {
      switch (widget.kind) {
        case ToolBubbleKind.pen:
          final pen = Pen.currentPen;
          pen.color = opaque;
          if (pen is ShapePen) {
            stows.lastShapePenColor.value = opaque.toARGB32();
          } else if (pen.pressureEnabled) {
            stows.lastFountainPenColor.value = opaque.toARGB32();
          } else {
            stows.lastBallpointPenColor.value = opaque.toARGB32();
          }
          widget.onPenChanged(pen);
        case ToolBubbleKind.pencil:
          final pencil = Pencil.currentPencil;
          pencil.color = opaque;
          stows.lastPencilColor.value = opaque.toARGB32();
          widget.onPenChanged(pencil);
        case ToolBubbleKind.highlighter:
          final hl = Highlighter.currentHighlighter;
          final c = opaque.withAlpha(stows.lastHighlighterAlpha.value);
          hl.color = c;
          stows.lastHighlighterColor.value = c.toARGB32();
          widget.onPenChanged(hl);
        case ToolBubbleKind.laser:
          LaserPointer.currentLaserPointer.color = opaque;
          stows.lastLaserColor.value = opaque.toARGB32();
        case ToolBubbleKind.shape:
          final sp = ShapePen.currentShapePen;
          sp.color = opaque;
          stows.lastShapePenColor.value = opaque.toARGB32();
          widget.onPenChanged(sp);
      }
      widget.onUiUpdated();
    });
  }

  void _setSize(double size) {
    setState(() {
      switch (widget.kind) {
        case ToolBubbleKind.pen:
          final pen = Pen.currentPen;
          pen.options = pen.options.copyWith(size: size);
          if (pen is ShapePen) {
            stows.lastShapePenOptions.value = pen.options;
          } else if (pen.pressureEnabled) {
            stows.lastFountainPenOptions.value = pen.options;
          } else {
            stows.lastBallpointPenOptions.value = pen.options;
          }
          widget.onPenChanged(pen);
        case ToolBubbleKind.pencil:
          final pencil = Pencil.currentPencil;
          pencil.options = pencil.options.copyWith(size: size);
          stows.lastPencilOptions.value = pencil.options;
          widget.onPenChanged(pencil);
        case ToolBubbleKind.highlighter:
          final hl = Highlighter.currentHighlighter;
          hl.options = hl.options.copyWith(size: size);
          stows.lastHighlighterOptions.value = hl.options;
          widget.onPenChanged(hl);
        case ToolBubbleKind.laser:
          stows.lastLaserSize.value = size;
          LaserPointer.currentLaserPointer.options = StrokeOptions(
            size: size,
            smoothing: 0.7,
            streamline: 0.7,
          );
        case ToolBubbleKind.shape:
          final sp = ShapePen.currentShapePen;
          sp.options = sp.options.copyWith(size: size);
          stows.lastShapePenOptions.value = sp.options;
          widget.onPenChanged(sp);
      }
      widget.onUiUpdated();
    });
  }

  List<_StylePreset> _stylePresets() {
    switch (widget.kind) {
      case ToolBubbleKind.pen:
        return [
          _StylePreset(
            label: '钢笔',
            icon: Icons.edit,
            isSelected: () {
              final p = Pen.currentPen;
              return p is! ShapePen &&
                  p.pressureEnabled &&
                  p.options.thinning < 0.72;
            },
            apply: () {
              final c = Pen.currentPen.color;
              final s = Pen.currentPen.options.size.clamp(2.0, 12.0);
              final p = Pen.fountainPen()
                ..color = c
                ..pressureEnabled = true
                ..options = Pen.fountainPenOptions.copyWith(size: s);
              Pen.currentPen = p;
              stows.lastFountainPenOptions.value = p.options;
              stows.lastFountainPenColor.value = c.toARGB32();
              widget.onPenChanged(p);
            },
          ),
          _StylePreset(
            label: '圆珠笔',
            icon: Icons.create_outlined,
            isSelected: () {
              final p = Pen.currentPen;
              return p is! ShapePen &&
                  !p.pressureEnabled &&
                  p.options.size > 2.3;
            },
            apply: () {
              final c = Pen.currentPen.color;
              final s = Pen.currentPen.options.size.clamp(2.8, 10.0);
              final p = Pen.ballpointPen()
                ..color = c
                ..pressureEnabled = false
                ..options = Pen.ballpointPenOptions.copyWith(size: s);
              Pen.currentPen = p;
              stows.lastBallpointPenOptions.value = p.options;
              stows.lastBallpointPenColor.value = c.toARGB32();
              widget.onPenChanged(p);
            },
          ),
          _StylePreset(
            label: '秀丽笔',
            icon: Icons.brush_outlined,
            isSelected: () {
              final p = Pen.currentPen;
              return p is! ShapePen &&
                  p.pressureEnabled &&
                  p.options.thinning >= 0.72;
            },
            apply: () {
              final c = Pen.currentPen.color;
              final p = Pen.fountainPen()
                ..color = c
                ..pressureEnabled = true
                ..options = Pen.fountainPenOptions.copyWith(
                  size: 6.5,
                  thinning: 0.78,
                  smoothing: 0.65,
                  streamline: 0.55,
                  start: StrokeEndOptions.start(
                    taperEnabled: true,
                    customTaper: 0.8,
                  ),
                  end: StrokeEndOptions.end(
                    taperEnabled: true,
                    customTaper: 1.0,
                  ),
                );
              Pen.currentPen = p;
              stows.lastFountainPenOptions.value = p.options;
              widget.onPenChanged(p);
            },
          ),
          _StylePreset(
            label: '细线笔',
            icon: Icons.horizontal_rule,
            isSelected: () {
              final p = Pen.currentPen;
              return p is! ShapePen &&
                  !p.pressureEnabled &&
                  p.options.size <= 2.3;
            },
            apply: () {
              final c = Pen.currentPen.color;
              final p = Pen.ballpointPen()
                ..color = c
                ..pressureEnabled = false
                ..options = Pen.ballpointPenOptions.copyWith(
                  size: 2.0,
                  thinning: 0.0,
                );
              Pen.currentPen = p;
              stows.lastBallpointPenOptions.value = p.options;
              widget.onPenChanged(p);
            },
          ),
          _StylePreset(
            label: '图形笔',
            icon: Icons.interests_outlined,
            isSelected: () => Pen.currentPen is ShapePen,
            apply: () {
              final c = Pen.currentPen.color;
              final p = ShapePen()
                ..color = c
                ..options = Pen.shapePenOptions.copyWith(
                  size: Pen.currentPen.options.size.clamp(2.0, 12.0),
                );
              Pen.currentPen = p;
              stows.lastShapePenOptions.value = p.options;
              widget.onPenChanged(p);
            },
          ),
        ];
      case ToolBubbleKind.pencil:
        return [
          _StylePreset(
            label: '自动铅',
            icon: Icons.edit_outlined,
            isSelected: () => Pencil.currentPencil.options.size < 3.2,
            apply: () {
              final pencil = Pencil.currentPencil;
              pencil.options = Pen.pencilOptions.copyWith(
                size: 2.2,
                thinning: 0.25,
              );
              stows.lastPencilOptions.value = pencil.options;
              widget.onPenChanged(pencil);
            },
          ),
          _StylePreset(
            label: 'HB 素描',
            icon: Icons.draw_outlined,
            isSelected: () {
              final s = Pencil.currentPencil.options.size;
              return s >= 3.2 && s < 6.0;
            },
            apply: () {
              final pencil = Pencil.currentPencil;
              pencil.options = Pen.pencilOptions.copyWith(size: 4.5);
              stows.lastPencilOptions.value = pencil.options;
              widget.onPenChanged(pencil);
            },
          ),
          _StylePreset(
            label: '2B 浓黑',
            icon: Icons.gesture,
            isSelected: () {
              final s = Pencil.currentPencil.options.size;
              return s >= 6.0 && s < 10.0;
            },
            apply: () {
              final pencil = Pencil.currentPencil;
              pencil.options = Pen.pencilOptions.copyWith(
                size: 7.5,
                thinning: 0.55,
              );
              stows.lastPencilOptions.value = pencil.options;
              widget.onPenChanged(pencil);
            },
          ),
          _StylePreset(
            label: '木炭笔',
            icon: Icons.brush,
            isSelected: () => Pencil.currentPencil.options.size >= 10.0,
            apply: () {
              final pencil = Pencil.currentPencil;
              pencil.options = Pen.pencilOptions.copyWith(
                size: 13.0,
                thinning: 0.7,
              );
              stows.lastPencilOptions.value = pencil.options;
              widget.onPenChanged(pencil);
            },
          ),
        ];
      case ToolBubbleKind.highlighter:
        return [
          _StylePreset(
            label: '窄行划重点',
            icon: Icons.format_underline,
            isSelected: () =>
                stows.lastHighlighterAlpha.value > 75 &&
                Highlighter.currentHighlighter.options.size <= 27,
            apply: () {
              stows.lastHighlighterAlpha.value = 100;
              final hl = Highlighter.currentHighlighter;
              hl.color = hl.color.withAlpha(100);
              hl.options = Pen.highlighterOptions.copyWith(size: 20);
              stows.lastHighlighterOptions.value = hl.options;
              widget.onPenChanged(hl);
            },
          ),
          _StylePreset(
            label: '经典平头',
            icon: Icons.border_color_outlined,
            isSelected: () =>
                stows.lastHighlighterAlpha.value > 75 &&
                Highlighter.currentHighlighter.options.size > 27 &&
                Highlighter.currentHighlighter.options.size < 48,
            apply: () {
              stows.lastHighlighterAlpha.value = 100;
              final hl = Highlighter.currentHighlighter;
              hl.color = hl.color.withAlpha(100);
              hl.options = Pen.highlighterOptions.copyWith(size: 36);
              stows.lastHighlighterOptions.value = hl.options;
              widget.onPenChanged(hl);
            },
          ),
          _StylePreset(
            label: '宽幅涂块',
            icon: Icons.crop_7_5,
            isSelected: () =>
                stows.lastHighlighterAlpha.value > 75 &&
                Highlighter.currentHighlighter.options.size >= 48,
            apply: () {
              stows.lastHighlighterAlpha.value = 90;
              final hl = Highlighter.currentHighlighter;
              hl.color = hl.color.withAlpha(90);
              hl.options = Pen.highlighterOptions.copyWith(size: 58);
              stows.lastHighlighterOptions.value = hl.options;
              widget.onPenChanged(hl);
            },
          ),
          _StylePreset(
            label: '柔和淡彩',
            icon: Icons.opacity,
            isSelected: () => stows.lastHighlighterAlpha.value <= 75,
            apply: () {
              stows.lastHighlighterAlpha.value = 60;
              final hl = Highlighter.currentHighlighter;
              hl.color = hl.color.withAlpha(60);
              hl.options = Pen.highlighterOptions.copyWith(size: 38);
              stows.lastHighlighterOptions.value = hl.options;
              widget.onPenChanged(hl);
            },
          ),
        ];
      case ToolBubbleKind.laser:
        return const [];
      case ToolBubbleKind.shape:
        final disabledShapes = DisabledPackItems.load().shapes;
        final customShapes = SmartShapeRecognizer.decodeTemplates(
          stows.customShapeTemplatesJson.value,
        ).where((tpl) => !disabledShapes.contains(tpl.name));
        return [
          for (final shape in PresetShape.values)
            _StylePreset(
              label: shape.label,
              icon: shape.icon,
              isSelected: () =>
                  ShapePen.activeCustomTemplate == null &&
                  ShapePen.activePreset == shape,
              apply: () {
                ShapePen.activeCustomTemplate = null;
                ShapePen.activePreset = shape;
                widget.onPenChanged(ShapePen.currentShapePen);
              },
            ),
          for (final tpl in customShapes)
            _StylePreset(
              label: tpl.name,
              icon: Icons.star_border_rounded,
              isSelected: () => ShapePen.activeCustomTemplate?.id == tpl.id,
              apply: () {
                ShapePen.activeCustomTemplate = tpl;
                widget.onPenChanged(ShapePen.currentShapePen);
              },
            ),
        ];
    }
  }

  List<_StylePreset> _importedBrushPresets() {
    final kindName = widget.kind.name;
    final disabledBrushes = DisabledPackItems.load().brushes;
    final imported = SaberPack.decodeBrushes(stows.importedBrushesJson.value)
        .where(
          (b) =>
              b.kind == kindName &&
              !disabledBrushes.contains('${b.kind}:${b.label}'),
        );
    return [
      for (final b in imported)
        _StylePreset(
          label: b.label,
          icon: Icons.auto_awesome_outlined,
          isSelected: () => _selectedPresetOverride == b.label,
          apply: () {
            final opts = StrokeOptions(
              size: b.size,
              thinning: b.thinning,
              smoothing: b.smoothing,
              streamline: b.streamline,
              start: b.taperStart > 0
                  ? StrokeEndOptions.start(
                      taperEnabled: true,
                      customTaper: b.taperStart,
                    )
                  : StrokeEndOptions.start(),
              end: b.taperEnd > 0
                  ? StrokeEndOptions.end(
                      taperEnabled: true,
                      customTaper: b.taperEnd,
                    )
                  : StrokeEndOptions.end(),
            );
            switch (widget.kind) {
              case ToolBubbleKind.pen:
                final pen = b.pressureEnabled
                    ? Pen.fountainPen()
                    : Pen.ballpointPen();
                pen
                  ..color = Color(
                    b.defaultColor ?? Pen.currentPen.color.toARGB32(),
                  ).withAlpha(0xFF)
                  ..pressureEnabled = b.pressureEnabled
                  ..options = opts;
                Pen.currentPen = pen;
                if (b.pressureEnabled) {
                  stows.lastFountainPenOptions.value = opts;
                  stows.lastFountainPenColor.value = pen.color.toARGB32();
                } else {
                  stows.lastBallpointPenOptions.value = opts;
                  stows.lastBallpointPenColor.value = pen.color.toARGB32();
                }
                widget.onPenChanged(pen);
              case ToolBubbleKind.pencil:
                final pencil = Pencil.currentPencil;
                pencil.options = opts;
                if (b.defaultColor != null) {
                  pencil.color = Color(b.defaultColor!).withAlpha(0xFF);
                  stows.lastPencilColor.value = pencil.color.toARGB32();
                }
                stows.lastPencilOptions.value = opts;
                widget.onPenChanged(pencil);
              case ToolBubbleKind.highlighter:
                final hl = Highlighter.currentHighlighter;
                final alpha = b.alpha ?? stows.lastHighlighterAlpha.value;
                stows.lastHighlighterAlpha.value = alpha;
                hl.options = opts;
                hl.color = Color(
                  b.defaultColor ?? hl.color.toARGB32(),
                ).withAlpha(alpha);
                stows.lastHighlighterColor.value = hl.color.toARGB32();
                stows.lastHighlighterOptions.value = opts;
                widget.onPenChanged(hl);
              case ToolBubbleKind.laser:
                stows.lastLaserSize.value = b.size;
                if (b.defaultColor != null) {
                  final c = Color(b.defaultColor!).withAlpha(0xFF);
                  LaserPointer.currentLaserPointer.color = c;
                  stows.lastLaserColor.value = c.toARGB32();
                }
                LaserPointer.currentLaserPointer.options = opts;
              case ToolBubbleKind.shape:
                break;
            }
          },
        ),
    ];
  }

  Future<void> _openSaberPackDialog() async {
    await showDialog<void>(
      context: context,
      builder: (_) => SaberPackDialog(
        onChanged: () {
          if (!mounted) return;
          setState(() {
            _orderedPalettes = _loadOrderedPalettes();
            _customColors = _loadCustomColors();
          });
          widget.onUiUpdated();
        },
      ),
    );
  }

  Future<void> _openCustomShapeLibrary() async {
    await showDialog<void>(
      context: context,
      builder: (_) => const CustomShapeTemplateDialog(),
    );
    if (mounted) {
      setState(() {});
      widget.onUiUpdated();
    }
  }

  Future<void> _openCustomColorPicker() async {
    var picked = _currentColor().withAlpha(0xFF);
    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('自定义颜色'),
        content: SingleChildScrollView(
          child: ColorPicker(
            color: picked,
            onColorChanged: (c) => picked = c,
            pickersEnabled: const <ColorPickerType, bool>{
              ColorPickerType.wheel: true,
              ColorPickerType.primary: true,
            },
            showColorCode: true,
            colorCodeHasColor: true,
            width: 30,
            height: 30,
            borderRadius: 15,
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
    _setColor(opaque);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final defaultPresets = [
      ..._stylePresets(),
      ..._importedBrushPresets(),
    ];
    final presets = _applyStylePresetOrder(defaultPresets);
    final currentColor = _currentColor();
    final (minSize, maxSize, divisions) = switch (widget.kind) {
      ToolBubbleKind.pen => (1.0, 25.0, 24),
      ToolBubbleKind.pencil => (1.0, 18.0, 17),
      ToolBubbleKind.highlighter => (10.0, 80.0, 35),
      ToolBubbleKind.laser => (3.0, 18.0, 15),
      ToolBubbleKind.shape => (1.0, 18.0, 17),
    };
    final size = _currentSize().clamp(minSize, maxSize);
    final previewDiameter =
        (size * (widget.kind == ToolBubbleKind.highlighter ? 0.45 : 1.4))
            .clamp(6.0, 28.0);
    final palette = _orderedPalettes.firstWhere(
      (p) => p.name == _activePaletteName,
      orElse: () => _orderedPalettes.first,
    );
    final title = switch (widget.kind) {
      ToolBubbleKind.pen => '钢笔与笔刷',
      ToolBubbleKind.pencil => '铅笔样式',
      ToolBubbleKind.highlighter => '荧光笔样式',
      ToolBubbleKind.laser => '激光笔',
      ToolBubbleKind.shape => '形状画笔（拖动画图）',
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (presets.length >= 2)
              InkWell(
                onTap: () => _openStylePresetOrderDialog(presets, defaultPresets),
                borderRadius: BorderRadius.circular(12),
                child: Tooltip(
                  message: '调整笔刷顺序',
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.reorder_rounded,
                      size: 16,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (presets.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final preset in presets)
                () {
                  final selected =
                      _selectedPresetOverride == preset.label ||
                      (_selectedPresetOverride == null && preset.isSelected());
                  return ChoiceChip(
                    avatar: Icon(
                      preset.icon,
                      size: 15,
                      color: selected
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                    label: Text(
                      preset.label,
                      style: TextStyle(
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected
                            ? colorScheme.onPrimaryContainer
                            : colorScheme.onSurface,
                      ),
                    ),
                    selected: selected,
                    showCheckmark: false,
                    selectedColor: colorScheme.primaryContainer,
                    side: BorderSide(
                      color: selected
                          ? colorScheme.primary
                          : colorScheme.outlineVariant,
                      width: selected ? 1.8 : 1.0,
                    ),
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      _selectedPresetOverride = preset.label;
                      preset.apply();
                      setState(() {});
                      widget.onUiUpdated();
                    },
                  );
                }(),
            ],
          ),
        ],
        if (widget.kind == ToolBubbleKind.shape) ...[
          const SizedBox(height: 6),
          // Context-sensitive parameters: ONLY show options relevant to the
          // currently selected preset shape!
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (ShapePen.activeCustomTemplate == null &&
                  ShapePen.activePreset != PresetShape.freeform) ...[
                ChoiceChip(
                  label: const Text('实线'),
                  visualDensity: VisualDensity.compact,
                  showCheckmark: false,
                  selected: !ShapePen.dashed,
                  onSelected: (_) => setState(() => ShapePen.dashed = false),
                ),
                ChoiceChip(
                  label: const Text('虚线'),
                  visualDensity: VisualDensity.compact,
                  showCheckmark: false,
                  selected: ShapePen.dashed,
                  onSelected: (_) => setState(() => ShapePen.dashed = true),
                ),
              ],
              if (ShapePen.activeCustomTemplate == null &&
                  (ShapePen.activePreset == PresetShape.line ||
                      ShapePen.activePreset == PresetShape.arrow ||
                      ShapePen.activePreset == PresetShape.doubleArrow))
                FilterChip(
                  label: const Text('角度吸附'),
                  visualDensity: VisualDensity.compact,
                  selected: ShapePen.angleSnap,
                  onSelected: (v) => setState(() => ShapePen.angleSnap = v),
                ),
              if (ShapePen.activeCustomTemplate == null &&
                  (ShapePen.activePreset == PresetShape.circle ||
                      ShapePen.activePreset == PresetShape.oval))
                FilterChip(
                  label: const Text('中心十字'),
                  visualDensity: VisualDensity.compact,
                  selected: ShapePen.shapeCenterGuide,
                  onSelected: (v) =>
                      setState(() => ShapePen.shapeCenterGuide = v),
                ),
              OutlinedButton.icon(
                onPressed: _openCustomShapeLibrary,
                icon: const Icon(Icons.draw_outlined, size: 15),
                label: const Text('管理形状库'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
          if (ShapePen.activeCustomTemplate == null &&
              (ShapePen.activePreset == PresetShape.arrow ||
                  ShapePen.activePreset == PresetShape.doubleArrow)) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                for (final (label, scale) in const [
                  ('小箭头', 0.7),
                  ('中箭头', 1.0),
                  ('大箭头', 1.45),
                ])
                  ChoiceChip(
                    label: Text(label),
                    visualDensity: VisualDensity.compact,
                    showCheckmark: false,
                    selected: (ShapePen.arrowHeadScale - scale).abs() < 0.05,
                    onSelected: (_) =>
                        setState(() => ShapePen.arrowHeadScale = scale),
                  ),
              ],
            ),
          ],
          if (ShapePen.activeCustomTemplate == null &&
              ShapePen.activePreset == PresetShape.rectangle) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                for (final (label, r) in const [
                  ('直角', 0.0),
                  ('小圆角', 12.0),
                  ('大圆角', 26.0),
                ])
                  ChoiceChip(
                    label: Text(label),
                    visualDensity: VisualDensity.compact,
                    showCheckmark: false,
                    selected: (ShapePen.rectCornerRadius - r).abs() < 1,
                    onSelected: (_) =>
                        setState(() => ShapePen.rectCornerRadius = r),
                  ),
              ],
            ),
          ],
          if (ShapePen.activeCustomTemplate == null &&
              ShapePen.activePreset == PresetShape.freeform) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                for (final (label, level) in const [
                  ('宽松匹配', 0),
                  ('标准匹配', 1),
                  ('严格防误触', 2),
                ])
                  ChoiceChip(
                    label: Text(label),
                    visualDensity: VisualDensity.compact,
                    showCheckmark: false,
                    selected: ShapePen.recognitionStrictness == level,
                    onSelected: (_) =>
                        setState(() => ShapePen.recognitionStrictness = level),
                  ),
              ],
            ),
          ],
          if (ShapePen.activeCustomTemplate == null &&
              ShapePen.activePreset == PresetShape.coordinate) ...[
            const SizedBox(height: 6),
            TextButton.icon(
              onPressed: () => setState(
                () => _shapeOptionsExpanded = !_shapeOptionsExpanded,
              ),
              icon: Icon(
                _shapeOptionsExpanded ? Icons.expand_less : Icons.tune_rounded,
                size: 16,
              ),
              label: Text(_shapeOptionsExpanded ? '收起坐标参数' : '坐标轴参数'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
            ),
            if (_shapeOptionsExpanded)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.45,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        ChoiceChip(
                          label: const Text('十字四象限'),
                          visualDensity: VisualDensity.compact,
                          showCheckmark: false,
                          selected: !ShapePen.firstQuadrantAxes,
                          onSelected: (_) => setState(
                            () => ShapePen.firstQuadrantAxes = false,
                          ),
                        ),
                        ChoiceChip(
                          label: const Text('第一象限'),
                          visualDensity: VisualDensity.compact,
                          showCheckmark: false,
                          selected: ShapePen.firstQuadrantAxes,
                          onSelected: (_) => setState(
                            () => ShapePen.firstQuadrantAxes = true,
                          ),
                        ),
                        FilterChip(
                          label: const Text('带刻度线'),
                          visualDensity: VisualDensity.compact,
                          selected: ShapePen.axisTicks,
                          onSelected: (v) =>
                              setState(() => ShapePen.axisTicks = v),
                        ),
                      ],
                    ),
                    if (ShapePen.axisTicks)
                      Row(
                        children: [
                          Text(
                            '刻度数 ${ShapePen.axisTickCount}',
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                          Expanded(
                            child: Slider(
                              value: ShapePen.axisTickCount.toDouble(),
                              min: 2,
                              max: 10,
                              divisions: 8,
                              onChanged: (v) => setState(
                                () => ShapePen.axisTickCount = v.round(),
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        ],
        if (widget.kind == ToolBubbleKind.laser) ...[
          const SizedBox(height: 8),
          Text(
            '笔迹保留模式',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (mode, label) in const [
                (LaserPointerMode.fadeOut, '自动淡出'),
                (LaserPointerMode.holdIndependent, '独立保留'),
                (LaserPointerMode.persistent, '常驻保留'),
              ])
                ChoiceChip(
                  label: Text(label),
                  visualDensity: VisualDensity.compact,
                  showCheckmark: false,
                  selected: stows.laserPointerMode.value == mode,
                  onSelected: (_) {
                    setState(() {
                      stows.laserPointerMode.value = mode;
                    });
                    widget.onUiUpdated();
                  },
                ),
            ],
          ),
          if (stows.laserPointerMode.value ==
              LaserPointerMode.holdIndependent) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                for (final sec in const [3, 5, 8, 12])
                  ChoiceChip(
                    label: Text('${sec}s'),
                    visualDensity: VisualDensity.compact,
                    showCheckmark: false,
                    selected: stows.laserHoldSeconds.value == sec,
                    onSelected: (_) {
                      setState(() {
                        stows.laserHoldSeconds.value = sec;
                      });
                    },
                  ),
              ],
            ),
          ],
          if (widget.onClearLaser != null) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () {
                  widget.onClearLaser?.call();
                  widget.onUiUpdated();
                },
                icon: const Icon(Icons.cleaning_services_outlined, size: 15),
                label: const Text('清空全部激光笔迹'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
          ],
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Text(
              '预设色盘',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 4),
            InkWell(
              onTap: _openPaletteOrderDialog,
              borderRadius: BorderRadius.circular(12),
              child: Tooltip(
                message: '调整色盘顺序',
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.reorder_rounded,
                    size: 16,
                    color: colorScheme.primary,
                  ),
                ),
              ),
            ),
            InkWell(
              onTap: _openSaberPackDialog,
              borderRadius: BorderRadius.circular(12),
              child: Tooltip(
                message: '导入/导出扩展包（色盘/笔刷/形状）',
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.extension_outlined,
                    size: 16,
                    color: colorScheme.primary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 2),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final g in _orderedPalettes)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(g.name),
                          visualDensity: VisualDensity.compact,
                          selected: palette.name == g.name,
                          onSelected: (_) =>
                              setState(() => _activePaletteName = g.name),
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
              _dot(
                rawColor,
                selected:
                    currentColor.withAlpha(0xFF).toARGB32() ==
                    Color(rawColor).withAlpha(0xFF).toARGB32(),
                onTap: () => _setColor(rawColor),
              ),
          ],
        ),
        const SizedBox(height: 10),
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
            if (_customColors.length >= 2) ...[
              const SizedBox(width: 4),
              InkWell(
                onTap: _openCustomColorsOrderDialog,
                borderRadius: BorderRadius.circular(12),
                child: Tooltip(
                  message: '排序或管理自定义颜色',
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      Icons.reorder_rounded,
                      size: 15,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            InkWell(
              onTap: _openCustomColorPicker,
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
              _dot(
                rawColor,
                selected:
                    currentColor.withAlpha(0xFF).toARGB32() ==
                    Color(rawColor).withAlpha(0xFF).toARGB32(),
                onTap: () => _setColor(rawColor),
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
                    color: currentColor,
                    border: Border.all(color: Colors.black26),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Slider(
                value: size,
                min: minSize,
                max: maxSize,
                divisions: divisions,
                onChanged: _setSize,
              ),
            ),
            SizedBox(
              width: 30,
              child: Text(
                size.toStringAsFixed(size < 10 ? 1 : 0),
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _dot(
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
