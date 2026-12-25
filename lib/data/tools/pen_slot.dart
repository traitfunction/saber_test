import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pencil.dart';
import 'package:saber/data/tools/shape_pen.dart';
import 'package:sbn/tool_id.dart';

/// An independent pen preset slot with its own tool type, color, size, and
/// pressure toggle (like Noteshelf / Goodnotes favorite pen slots).
class PenSlot {
  new({
    required this.id,
    required this.toolId,
    required this.colorValue,
    required this.size,
    required this.pressureEnabled,
  });

  final String id;
  ToolId toolId;
  int colorValue;
  double size;
  bool pressureEnabled;

  Color get color => Color(colorValue);

  PenSlot copy() => PenSlot(
    id: id,
    toolId: toolId,
    colorValue: colorValue,
    size: size,
    pressureEnabled: pressureEnabled,
  );

  /// Builds a live [Pen] instance from this slot's independent properties.
  Pen toPen() {
    switch (toolId) {
      case ToolId.fountainPen:
        return Pen.fountainPen()
          ..color = color
          ..pressureEnabled = pressureEnabled
          ..options = Pen.fountainPenOptions.copyWith(size: size);
      case ToolId.ballpointPen:
        return Pen.ballpointPen()
          ..color = color
          ..pressureEnabled = pressureEnabled
          ..options = Pen.ballpointPenOptions.copyWith(size: size);
      case ToolId.shapePen:
        return ShapePen()
          ..color = color
          ..pressureEnabled = pressureEnabled
          ..options = Pen.shapePenOptions.copyWith(size: size);
      case ToolId.highlighter:
        return Highlighter()
          ..color = color.withAlpha(Highlighter.alpha)
          ..pressureEnabled = false
          ..options = Pen.highlighterOptions.copyWith(size: size);
      case ToolId.pencil:
        return Pencil()
          ..color = color
          ..pressureEnabled = pressureEnabled
          ..options = Pen.pencilOptions.copyWith(size: size);
      default:
        return Pen.fountainPen()
          ..color = color
          ..pressureEnabled = pressureEnabled
          ..options = Pen.fountainPenOptions.copyWith(size: size);
    }
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'ty': toolId.name,
    'c': colorValue,
    's': size,
    'p': pressureEnabled,
  };

  factory fromJson(Map<String, dynamic> json) {
    final toolName = json['ty'] as String?;
    final toolId = ToolId.values.firstWhere(
      (t) => t.name == toolName,
      orElse: () => ToolId.fountainPen,
    );
    return PenSlot(
      id: (json['id'] as String?) ?? 'slot_${DateTime.now().microsecondsSinceEpoch}',
      toolId: toolId,
      colorValue: (json['c'] as num?)?.toInt() ?? 0xFF1A1A1A,
      size: ((json['s'] as num?)?.toDouble() ?? 4.0).clamp(1.0, 100.0),
      pressureEnabled: json['p'] as bool? ?? toolId == ToolId.fountainPen,
    );
  }

  static List<PenSlot> defaults() => <PenSlot>[
    PenSlot(
      id: 'slot_black',
      toolId: ToolId.fountainPen,
      colorValue: 0xFF1A1A1A,
      size: 4.0,
      pressureEnabled: true,
    ),
    PenSlot(
      id: 'slot_red',
      toolId: ToolId.ballpointPen,
      colorValue: 0xFFD93025,
      size: 3.5,
      pressureEnabled: false,
    ),
    PenSlot(
      id: 'slot_blue',
      toolId: ToolId.ballpointPen,
      colorValue: 0xFF1A73E8,
      size: 3.5,
      pressureEnabled: false,
    ),
    PenSlot(
      id: 'slot_highlight',
      toolId: ToolId.highlighter,
      colorValue: Colors.yellow.withAlpha(Highlighter.alpha).toARGB32(),
      size: 36.0,
      pressureEnabled: false,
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

extension StrokeOptionsSizeHelper on StrokeOptions {
  double get clampedPenSize => size.clamp(1.0, 100.0);
}
