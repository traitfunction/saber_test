import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pencil.dart';
import 'package:saber/data/tools/shape_pen.dart';
import 'package:sbn/tool_id.dart';

/// Backward-compatible brush style presets stored inside a [PenSlot].
/// All presets map cleanly to Saber's existing [ToolId]s so `.sbn2`/`.sba`
/// files remain 100% compatible with upstream Saber.
enum PenBrushPreset {
  fountain('钢笔', ToolId.fountainPen, Icons.edit),
  ballpoint('圆珠笔', ToolId.ballpointPen, Icons.create_outlined),
  brush('秀丽笔', ToolId.fountainPen, Icons.brush_outlined),
  fineLiner('细线笔', ToolId.ballpointPen, Icons.horizontal_rule),
  shape('图形笔', ToolId.shapePen, Icons.interests_outlined),
  pencil('铅笔', ToolId.pencil, Icons.draw_outlined),
  highlighter('荧光笔', ToolId.highlighter, Icons.border_color_outlined);

  const new(this.label, this.baseToolId, this.icon);

  final String label;
  final ToolId baseToolId;
  final IconData icon;

  bool get isHighlighter => this == highlighter;
}

/// An independent pen preset slot with its own brush style, color, size, and
/// pressure toggle (all configured inside its own floating bubble).
class PenSlot {
  new({
    required this.id,
    required this.brush,
    required this.colorValue,
    required this.size,
    required this.pressureEnabled,
  });

  final String id;
  PenBrushPreset brush;
  int colorValue;
  double size;
  bool pressureEnabled;

  ToolId get toolId => brush.baseToolId;
  Color get color => Color(colorValue);

  PenSlot copy() => PenSlot(
    id: id,
    brush: brush,
    colorValue: colorValue,
    size: size,
    pressureEnabled: pressureEnabled,
  );

  /// Builds a live [Pen] instance from this slot's independent properties.
  Pen toPen() {
    switch (brush) {
      case PenBrushPreset.fountain:
        return Pen.fountainPen()
          ..color = color
          ..pressureEnabled = pressureEnabled
          ..options = Pen.fountainPenOptions.copyWith(size: size);
      case PenBrushPreset.ballpoint:
        return Pen.ballpointPen()
          ..color = color
          ..pressureEnabled = pressureEnabled
          ..options = Pen.ballpointPenOptions.copyWith(size: size);
      case PenBrushPreset.brush:
        return Pen.fountainPen()
          ..color = color
          ..pressureEnabled = true
          ..options = Pen.fountainPenOptions.copyWith(
            size: size,
            thinning: 0.78,
            smoothing: 0.65,
            streamline: 0.55,
            start: StrokeEndOptions.start(taperEnabled: true, customTaper: 0.8),
            end: StrokeEndOptions.end(taperEnabled: true, customTaper: 1.0),
          );
      case PenBrushPreset.fineLiner:
        return Pen.ballpointPen()
          ..color = color
          ..pressureEnabled = false
          ..options = Pen.ballpointPenOptions.copyWith(
            size: size,
            thinning: 0.0,
            smoothing: 0.4,
            streamline: 0.45,
          );
      case PenBrushPreset.shape:
        return ShapePen()
          ..color = color
          ..pressureEnabled = pressureEnabled
          ..options = Pen.shapePenOptions.copyWith(size: size);
      case PenBrushPreset.pencil:
        return Pencil()
          ..color = color
          ..pressureEnabled = pressureEnabled
          ..options = Pen.pencilOptions.copyWith(size: size);
      case PenBrushPreset.highlighter:
        return Highlighter()
          ..color = color.withAlpha(Highlighter.alpha)
          ..pressureEnabled = false
          ..options = Pen.highlighterOptions.copyWith(size: size);
    }
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'b': brush.name,
    'ty': toolId.name,
    'c': colorValue,
    's': size,
    'p': pressureEnabled,
  };

  factory fromJson(Map<String, dynamic> json) {
    final brushName = json['b'] as String?;
    PenBrushPreset? brush;
    if (brushName != null) {
      for (final b in PenBrushPreset.values) {
        if (b.name == brushName) {
          brush = b;
          break;
        }
      }
    }
    if (brush == null) {
      final toolName = json['ty'] as String?;
      brush = switch (toolName) {
        'ballpointPen' => PenBrushPreset.ballpoint,
        'shapePen' => PenBrushPreset.shape,
        'pencil' => PenBrushPreset.pencil,
        'highlighter' => PenBrushPreset.highlighter,
        _ => PenBrushPreset.fountain,
      };
    }

    return PenSlot(
      id: (json['id'] as String?) ??
          'slot_${DateTime.now().microsecondsSinceEpoch}',
      brush: brush,
      colorValue: (json['c'] as num?)?.toInt() ?? 0xFF1A1A1A,
      size: ((json['s'] as num?)?.toDouble() ?? 4.0).clamp(1.0, 100.0),
      pressureEnabled: json['p'] as bool? ?? brush == PenBrushPreset.fountain,
    );
  }

  static List<PenSlot> defaults() => <PenSlot>[
    PenSlot(
      id: 'slot_black',
      brush: PenBrushPreset.fountain,
      colorValue: 0xFF1A1A1A,
      size: 4.0,
      pressureEnabled: true,
    ),
    PenSlot(
      id: 'slot_red',
      brush: PenBrushPreset.ballpoint,
      colorValue: 0xFFD93025,
      size: 3.5,
      pressureEnabled: false,
    ),
    PenSlot(
      id: 'slot_blue',
      brush: PenBrushPreset.brush,
      colorValue: 0xFF1A73E8,
      size: 5.5,
      pressureEnabled: true,
    ),
    PenSlot(
      id: 'slot_highlight',
      brush: PenBrushPreset.highlighter,
      colorValue: Colors.yellow.withAlpha(Highlighter.alpha).toARGB32(),
      size: 36.0,
      pressureEnabled: false,
    ),
    PenSlot(
      id: 'slot_pencil',
      brush: PenBrushPreset.pencil,
      colorValue: 0xFF3C4043,
      size: 5.0,
      pressureEnabled: true,
    ),
  ];

  static String encodeList(List<PenSlot> slots) =>
      jsonEncode(slots.map((s) => s.toJson()).toList());

  static List<PenSlot> decodeList(String raw) {
    if (raw.trim().isEmpty) return defaults();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List || decoded.isEmpty) return defaults();
      final result = <PenSlot>[];
      for (final item in decoded) {
        if (item is Map) {
          result.add(PenSlot.fromJson(Map<String, dynamic>.from(item)));
        }
      }
      return result.isEmpty ? defaults() : result;
    } catch (_) {
      return defaults();
    }
  }
}
