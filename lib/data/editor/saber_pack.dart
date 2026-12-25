import 'dart:convert';

import 'package:flutter/painting.dart';
import 'package:saber/data/tools/smart_shape_recognizer.dart';

/// Data-driven color palette loaded from an external `.saberpack.json` / `.json`.
class PackPalette {
  const new({required this.name, required this.colors});

  final String name;
  final List<int> colors;

  Map<String, dynamic> toJson() => {
    'name': name,
    'colors': [
      for (final c in colors)
        '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
    ],
  };

  static PackPalette? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final name = (raw['name'] as String?)?.trim();
    final rawColors = raw['colors'];
    if (name == null || name.isEmpty || rawColors is! List) return null;
    final parsed = <int>[];
    for (final c in rawColors) {
      final argb = parseHexOrIntColor(c);
      if (argb != null) parsed.add(argb);
    }
    if (parsed.isEmpty) return null;
    return PackPalette(name: name, colors: parsed);
  }
}

/// Data-driven brush preset loaded from an external JSON pack so new pen,
/// pencil, or highlighter styles can be added without recompiling the APK.
class PackBrushPreset {
  const new({
    required this.label,
    required this.kind,
    required this.size,
    this.thinning = 0.5,
    this.smoothing = 0.5,
    this.streamline = 0.5,
    this.pressureEnabled = true,
    this.taperStart = 0.0,
    this.taperEnd = 0.0,
    this.alpha,
    this.defaultColor,
  });

  final String label;

  /// One of: `'pen'`, `'pencil'`, `'highlighter'`, `'laser'`.
  final String kind;
  final double size;
  final double thinning;
  final double smoothing;
  final double streamline;
  final bool pressureEnabled;
  final double taperStart;
  final double taperEnd;
  final int? alpha;
  final int? defaultColor;

  Map<String, dynamic> toJson() => {
    'label': label,
    'kind': kind,
    'size': size,
    'thinning': thinning,
    'smoothing': smoothing,
    'streamline': streamline,
    'pressureEnabled': pressureEnabled,
    'taperStart': taperStart,
    'taperEnd': taperEnd,
    if (alpha != null) 'alpha': alpha,
    if (defaultColor != null)
      'defaultColor':
          '#${(defaultColor! & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
  };

  static PackBrushPreset? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final label = (raw['label'] as String?)?.trim();
    final kind = (raw['kind'] as String?)?.trim().toLowerCase();
    if (label == null || label.isEmpty) return null;
    if (kind != 'pen' &&
        kind != 'pencil' &&
        kind != 'highlighter' &&
        kind != 'laser') {
      return null;
    }
    double numOr(String k, double fallback) {
      final v = raw[k];
      return v is num ? v.toDouble() : fallback;
    }

    return PackBrushPreset(
      label: label,
      kind: kind!,
      size: numOr('size', kind == 'highlighter' ? 32 : 4).clamp(1.0, 90.0),
      thinning: numOr('thinning', 0.5).clamp(-1.0, 1.0),
      smoothing: numOr('smoothing', 0.5).clamp(0.0, 1.0),
      streamline: numOr('streamline', 0.5).clamp(0.0, 1.0),
      pressureEnabled: raw['pressureEnabled'] is bool
          ? raw['pressureEnabled'] as bool
          : kind == 'pen',
      taperStart: numOr('taperStart', 0.0).clamp(0.0, 100.0),
      taperEnd: numOr('taperEnd', 0.0).clamp(0.0, 100.0),
      alpha: raw['alpha'] is num
          ? (raw['alpha'] as num).toInt().clamp(15, 255)
          : null,
      defaultColor: parseHexOrIntColor(raw['defaultColor']),
    );
  }
}

/// Unified incremental configuration/extension pack (`.saberpack.json` / `.json`).
///
/// Allows importing/exporting palettes, custom colors, brush presets, custom
/// `$P` shape templates, toolbar/AppBar layout presets, and HTML print CSS
/// snippets dynamically without rebuilding the APK.
class SaberPack {
  const new({
    this.schemaVersion = 1,
    this.name = 'Saber 扩展包',
    this.palettes = const [],
    this.customColors = const [],
    this.brushes = const [],
    this.shapes = const [],
    this.toolbarLayout,
    this.appBarLayout,
    this.paletteOrder,
  });

  final int schemaVersion;
  final String name;
  final List<PackPalette> palettes;
  final List<int> customColors;
  final List<PackBrushPreset> brushes;
  final List<CustomShapeTemplate> shapes;
  final Map<String, dynamic>? toolbarLayout;
  final Map<String, dynamic>? appBarLayout;
  final List<String>? paletteOrder;

  bool get isEmpty =>
      palettes.isEmpty &&
      customColors.isEmpty &&
      brushes.isEmpty &&
      shapes.isEmpty &&
      toolbarLayout == null &&
      appBarLayout == null &&
      (paletteOrder == null || paletteOrder!.isEmpty);

  String summaryText() {
    final parts = <String>[];
    if (palettes.isNotEmpty) parts.add('${palettes.length} 套色盘');
    if (customColors.isNotEmpty) parts.add('${customColors.length} 个颜色');
    if (brushes.isNotEmpty) parts.add('${brushes.length} 个笔刷');
    if (shapes.isNotEmpty) parts.add('${shapes.length} 个形状');
    if (toolbarLayout != null) parts.add('工具栏布局');
    if (appBarLayout != null) parts.add('顶栏布局');
    return parts.isEmpty ? '无有效配置项' : parts.join('、');
  }

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert({
    'saberPack': schemaVersion,
    'name': name,
    if (palettes.isNotEmpty)
      'palettes': [for (final p in palettes) p.toJson()],
    if (customColors.isNotEmpty)
      'customColors': [
        for (final c in customColors)
          '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
      ],
    if (brushes.isNotEmpty)
      'brushes': [for (final b in brushes) b.toJson()],
    if (shapes.isNotEmpty)
      'shapes': [
        for (final s in shapes)
          {
            'name': s.name,
            'strokes': [
              for (final st in s.canonicalStrokes)
                [
                  for (final pt in st)
                    [
                      double.parse(pt.dx.toStringAsFixed(4)),
                      double.parse(pt.dy.toStringAsFixed(4)),
                    ],
                ],
            ],
          },
      ],
    if (toolbarLayout != null) 'toolbarLayout': toolbarLayout,
    if (appBarLayout != null) 'appBarLayout': appBarLayout,
    if (paletteOrder != null) 'paletteOrder': paletteOrder,
  });

  static SaberPack? tryParse(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return null;

      final palettes = <PackPalette>[];
      if (decoded['palettes'] is List) {
        for (final item in decoded['palettes'] as List) {
          final p = PackPalette.fromJson(item);
          if (p != null) palettes.add(p);
        }
      }

      final customColors = <int>[];
      if (decoded['customColors'] is List) {
        for (final item in decoded['customColors'] as List) {
          final c = parseHexOrIntColor(item);
          if (c != null) customColors.add(c);
        }
      }

      final brushes = <PackBrushPreset>[];
      if (decoded['brushes'] is List) {
        for (final item in decoded['brushes'] as List) {
          final b = PackBrushPreset.fromJson(item);
          if (b != null) brushes.add(b);
        }
      }

      final shapes = <CustomShapeTemplate>[];
      if (decoded['shapes'] is List) {
        int idx = 0;
        for (final item in decoded['shapes'] as List) {
          final parsed = _parseShapeEntry(item, idx++);
          if (parsed != null) shapes.add(parsed);
        }
      }

      return SaberPack(
        schemaVersion: (decoded['saberPack'] as num?)?.toInt() ?? 1,
        name: (decoded['name'] as String?)?.trim().isNotEmpty == true
            ? (decoded['name'] as String).trim()
            : 'Saber 扩展包',
        palettes: palettes,
        customColors: customColors,
        brushes: brushes,
        shapes: shapes,
        toolbarLayout: decoded['toolbarLayout'] is Map
            ? (decoded['toolbarLayout'] as Map).cast<String, dynamic>()
            : null,
        appBarLayout: decoded['appBarLayout'] is Map
            ? (decoded['appBarLayout'] as Map).cast<String, dynamic>()
            : null,
        paletteOrder: decoded['paletteOrder'] is List
            ? (decoded['paletteOrder'] as List)
                  .whereType<String>()
                  .toList()
            : null,
      );
    } catch (_) {
      return null;
    }
  }

  static CustomShapeTemplate? _parseShapeEntry(dynamic raw, int idx) {
    if (raw is! Map) return null;
    // Allow either full serialized template JSON or simplified {name, strokes}.
    final full = CustomShapeTemplate.fromJson(raw);
    if (full != null) return full;

    final name = (raw['name'] as String?)?.trim();
    final rawStrokes = raw['strokes'];
    if (name == null || name.isEmpty || rawStrokes is! List) return null;

    final strokes = <List<Offset>>[];
    for (final s in rawStrokes) {
      if (s is! List) continue;
      final pts = <Offset>[];
      for (final pt in s) {
        if (pt is List && pt.length >= 2 && pt[0] is num && pt[1] is num) {
          pts.add(Offset((pt[0] as num).toDouble(), (pt[1] as num).toDouble()));
        }
      }
      if (pts.length >= 2) strokes.add(pts);
    }
    if (strokes.isEmpty) return null;

    return SmartShapeRecognizer.buildTemplate(
      id: 'pack_${DateTime.now().millisecondsSinceEpoch}_$idx',
      name: name,
      rawStrokes: strokes,
    );
  }

  static List<PackPalette> decodePalettes(String rawJson) {
    if (rawJson.trim().isEmpty) return <PackPalette>[];
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! List) return <PackPalette>[];
      return decoded
          .map(PackPalette.fromJson)
          .whereType<PackPalette>()
          .toList();
    } catch (_) {
      return <PackPalette>[];
    }
  }

  static String encodePalettes(List<PackPalette> list) =>
      jsonEncode([for (final p in list) p.toJson()]);

  static List<PackBrushPreset> decodeBrushes(String rawJson) {
    if (rawJson.trim().isEmpty) return <PackBrushPreset>[];
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! List) return <PackBrushPreset>[];
      return decoded
          .map(PackBrushPreset.fromJson)
          .whereType<PackBrushPreset>()
          .toList();
    } catch (_) {
      return <PackBrushPreset>[];
    }
  }

  static String encodeBrushes(List<PackBrushPreset> list) =>
      jsonEncode([for (final b in list) b.toJson()]);
}

int? parseHexOrIntColor(dynamic raw) {
  if (raw is int) return (raw & 0xFFFFFF) | 0xFF000000;
  if (raw is String) {
    var s = raw.trim();
    if (s.startsWith('#')) s = s.substring(1);
    if (s.startsWith('0x') || s.startsWith('0X')) s = s.substring(2);
    if (s.length == 6) s = 'FF$s';
    if (s.length == 8) {
      final v = int.tryParse(s, radix: 16);
      if (v != null) return v;
    }
  }
  return null;
}
