import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/editor/toast_bubble.dart';
import 'package:saber/data/editor/saber_pack.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/shape_pen.dart';
import 'package:saber/data/tools/smart_shape_recognizer.dart';

/// Persisted enable/disable sets for imported pack items so users can hide
/// unused palettes, brushes, or shapes without deleting them.
class DisabledPackItems {
  const new({
    required this.palettes,
    required this.brushes,
    required this.shapes,
  });

  final Set<String> palettes;
  final Set<String> brushes;
  final Set<String> shapes;

  static DisabledPackItems load() {
    final raw = stows.disabledPackItemsJson.value;
    if (raw.trim().isEmpty) {
      return DisabledPackItems(
        palettes: <String>{},
        brushes: <String>{},
        shapes: <String>{},
      );
    }
    try {
      final d = jsonDecode(raw);
      if (d is Map) {
        Set<String> readSet(String k) {
          final v = d[k];
          if (v is List) return v.whereType<String>().toSet();
          return <String>{};
        }

        return DisabledPackItems(
          palettes: readSet('palettes'),
          brushes: readSet('brushes'),
          shapes: readSet('shapes'),
        );
      }
    } catch (_) {}
    return DisabledPackItems(
      palettes: <String>{},
      brushes: <String>{},
      shapes: <String>{},
    );
  }

  void save() {
    stows.disabledPackItemsJson.value = jsonEncode({
      'palettes': palettes.toList(),
      'brushes': brushes.toList(),
      'shapes': shapes.toList(),
    });
  }
}

/// Management dialog for importing/exporting incremental `.saberpack.json`
/// extension packs with selective import checkboxes and per-item enable/disable
/// switches so unused items stop cluttering tool menus.
class SaberPackDialog extends StatefulWidget {
  const new({super.key, this.onChanged});

  final VoidCallback? onChanged;

  @override
  State<SaberPackDialog> createState() => _SaberPackDialogState();
}

class _SaberPackDialogState extends State<SaberPackDialog> {
  var _busy = false;
  late DisabledPackItems _disabled = DisabledPackItems.load();

  List<PackPalette> get _palettes =>
      SaberPack.decodePalettes(stows.importedPalettesJson.value);
  List<PackBrushPreset> get _brushes =>
      SaberPack.decodeBrushes(stows.importedBrushesJson.value);
  List<CustomShapeTemplate> get _shapes =>
      SmartShapeRecognizer.decodeTemplates(
        stows.customShapeTemplatesJson.value,
      );

  Future<void> _importPack() async {
    setState(() => _busy = true);
    try {
      final file = await FilePicker.pickFile(type: FileType.any);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      var raw = utf8.decode(bytes, allowMalformed: true);
      if (raw.startsWith('\uFEFF')) raw = raw.substring(1);
      final pack = SaberPack.tryParse(raw);
      if (pack == null || pack.isEmpty) {
        if (mounted) {
          ToastBubble.show(
            context,
            message: '未识别到有效的扩展包配置',
            icon: Icons.error_outline,
            duration: const Duration(milliseconds: 1800),
          );
        }
        return;
      }

      if (!mounted) return;
      final selected = await _showSelectiveImportDialog(pack);
      if (selected == null || !mounted) return;

      _mergePackIntoStows(selected);
      widget.onChanged?.call();
      setState(() {});
      ToastBubble.show(
        context,
        message: '已导入：${selected.summaryText()}',
        icon: Icons.check_circle_outline,
        duration: const Duration(milliseconds: 2200),
      );
    } catch (e, st) {
      debugPrint('PACK_DEBUG import failed: $e\n$st');
      if (mounted) {
        ToastBubble.show(
          context,
          message: '导入失败：$e',
          icon: Icons.error_outline,
          duration: const Duration(milliseconds: 2600),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<SaberPack?> _showSelectiveImportDialog(SaberPack pack) {
    final selPalettes = <String>{for (final p in pack.palettes) p.name};
    final selBrushes = <String>{
      for (final b in pack.brushes) '${b.kind}:${b.label}',
    };
    final selShapes = <String>{for (final s in pack.shapes) s.name};
    var includeColors = pack.customColors.isNotEmpty;
    var includeToolbar = pack.toolbarLayout != null;
    var includeAppBar = pack.appBarLayout != null;

    return showDialog<SaberPack>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('导入「${pack.name}」'),
          content: SizedBox(
            width: 340,
            height: 360,
            child: ListView(
              children: [
                Text(
                  '勾选你想导入的项目（不用的取消勾选，不占工具栏位置）：',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: ColorScheme.of(context).onSurfaceVariant,
                  ),
                ),
                if (pack.palettes.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text(
                    '色盘',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  for (final p in pack.palettes)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(p.name),
                      subtitle: Text('${p.colors.length} 色'),
                      value: selPalettes.contains(p.name),
                      onChanged: (v) => setDialogState(() {
                        if (v == true) {
                          selPalettes.add(p.name);
                        } else {
                          selPalettes.remove(p.name);
                        }
                      }),
                    ),
                ],
                if (pack.brushes.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  const Text(
                    '笔刷',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  for (final b in pack.brushes)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(b.label),
                      subtitle: Text('${b.kind} · ${b.size}'),
                      value: selBrushes.contains('${b.kind}:${b.label}'),
                      onChanged: (v) => setDialogState(() {
                        final k = '${b.kind}:${b.label}';
                        if (v == true) {
                          selBrushes.add(k);
                        } else {
                          selBrushes.remove(k);
                        }
                      }),
                    ),
                ],
                if (pack.shapes.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  const Text(
                    '形状模板',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  for (final s in pack.shapes)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(s.name),
                      subtitle: Text('${s.canonicalStrokes.length} 笔'),
                      value: selShapes.contains(s.name),
                      onChanged: (v) => setDialogState(() {
                        if (v == true) {
                          selShapes.add(s.name);
                        } else {
                          selShapes.remove(s.name);
                        }
                      }),
                    ),
                ],
                if (pack.customColors.isNotEmpty)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('自定义颜色（${pack.customColors.length} 个）'),
                    value: includeColors,
                    onChanged: (v) =>
                        setDialogState(() => includeColors = v ?? false),
                  ),
                if (pack.toolbarLayout != null)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('工具栏布局预设'),
                    value: includeToolbar,
                    onChanged: (v) =>
                        setDialogState(() => includeToolbar = v ?? false),
                  ),
                if (pack.appBarLayout != null)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('顶栏布局预设'),
                    value: includeAppBar,
                    onChanged: (v) =>
                        setDialogState(() => includeAppBar = v ?? false),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final filtered = SaberPack(
                  schemaVersion: pack.schemaVersion,
                  name: pack.name,
                  palettes: [
                    for (final p in pack.palettes)
                      if (selPalettes.contains(p.name)) p,
                  ],
                  brushes: [
                    for (final b in pack.brushes)
                      if (selBrushes.contains('${b.kind}:${b.label}')) b,
                  ],
                  shapes: [
                    for (final s in pack.shapes)
                      if (selShapes.contains(s.name)) s,
                  ],
                  customColors: includeColors ? pack.customColors : const [],
                  toolbarLayout: includeToolbar ? pack.toolbarLayout : null,
                  appBarLayout: includeAppBar ? pack.appBarLayout : null,
                  paletteOrder: pack.paletteOrder,
                );
                if (filtered.isEmpty) {
                  Navigator.pop(dialogContext);
                  return;
                }
                Navigator.pop(dialogContext, filtered);
              },
              child: const Text('确认导入'),
            ),
          ],
        ),
      ),
    );
  }

  void _mergePackIntoStows(SaberPack pack) {
    if (pack.palettes.isNotEmpty) {
      final existing = _palettes;
      final map = {for (final p in existing) p.name: p};
      for (final p in pack.palettes) {
        map[p.name] = p;
        _disabled.palettes.remove(p.name);
      }
      stows.importedPalettesJson.value = SaberPack.encodePalettes(
        map.values.toList(),
      );
    }

    if (pack.customColors.isNotEmpty) {
      final existing = <int>[];
      if (stows.customPenColorsJson.value.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(stows.customPenColorsJson.value);
          if (decoded is List) {
            existing.addAll(decoded.whereType<num>().map((e) => e.toInt()));
          }
        } catch (_) {}
      }
      for (final c in pack.customColors.reversed) {
        existing.remove(c);
        existing.insert(0, c);
      }
      if (existing.length > 32) {
        existing.removeRange(32, existing.length);
      }
      stows.customPenColorsJson.value = jsonEncode(existing);
    }

    if (pack.brushes.isNotEmpty) {
      final existing = _brushes;
      final map = {for (final b in existing) '${b.kind}:${b.label}': b};
      for (final b in pack.brushes) {
        final key = '${b.kind}:${b.label}';
        map[key] = b;
        _disabled.brushes.remove(key);
      }
      stows.importedBrushesJson.value = SaberPack.encodeBrushes(
        map.values.toList(),
      );
    }

    if (pack.shapes.isNotEmpty) {
      final existing = _shapes;
      final byName = {for (final s in existing) s.name: s};
      for (final s in pack.shapes) {
        byName[s.name] = s;
        _disabled.shapes.remove(s.name);
      }
      final merged = byName.values.toList();
      if (merged.length > 60) {
        merged.removeRange(60, merged.length);
      }
      stows.customShapeTemplatesJson.value =
          SmartShapeRecognizer.encodeTemplates(merged);
    }

    _disabled.save();
    if (pack.toolbarLayout != null) {
      stows.toolbarLayoutJson.value = jsonEncode(pack.toolbarLayout);
    }
    if (pack.appBarLayout != null) {
      stows.appBarLayoutJson.value = jsonEncode(pack.appBarLayout);
    }
    if (pack.paletteOrder != null && pack.paletteOrder!.isNotEmpty) {
      stows.paletteOrderJson.value = jsonEncode({'order': pack.paletteOrder});
    }
  }

  Future<void> _exportCurrentPack() async {
    try {
      final customColors = <int>[];
      if (stows.customPenColorsJson.value.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(stows.customPenColorsJson.value);
          if (decoded is List) {
            customColors.addAll(decoded.whereType<num>().map((e) => e.toInt()));
          }
        } catch (_) {}
      }

      Map<String, dynamic>? tryDecodeMap(String raw) {
        if (raw.trim().isEmpty) return null;
        try {
          final d = jsonDecode(raw);
          return d is Map ? d.cast<String, dynamic>() : null;
        } catch (_) {
          return null;
        }
      }

      final pack = SaberPack(
        name: '我的 Saber 配置包',
        palettes: _palettes,
        customColors: customColors,
        brushes: _brushes,
        shapes: _shapes,
        toolbarLayout: tryDecodeMap(stows.toolbarLayoutJson.value),
        appBarLayout: tryDecodeMap(stows.appBarLayoutJson.value),
      );
      final bytes = Uint8List.fromList(utf8.encode(pack.toPrettyJson()));
      await FileManager.exportFile(
        'my_saber_pack.saberpack.json',
        bytes,
        isImage: false,
        context: context,
      );
    } catch (e) {
      if (mounted) {
        ToastBubble.show(
          context,
          message: '导出失败：$e',
          icon: Icons.error_outline,
        );
      }
    }
  }

  void _togglePalette(String name, bool enable) {
    setState(() {
      if (enable) {
        _disabled.palettes.remove(name);
      } else {
        _disabled.palettes.add(name);
      }
      _disabled.save();
    });
    widget.onChanged?.call();
  }

  void _toggleBrush(String key, bool enable) {
    setState(() {
      if (enable) {
        _disabled.brushes.remove(key);
      } else {
        _disabled.brushes.add(key);
      }
      _disabled.save();
    });
    widget.onChanged?.call();
  }

  void _toggleShape(String name, bool enable) {
    setState(() {
      if (enable) {
        _disabled.shapes.remove(name);
      } else {
        _disabled.shapes.add(name);
        if (ShapePen.activeCustomTemplate?.name == name) {
          ShapePen.activeCustomTemplate = null;
        }
      }
      _disabled.save();
    });
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final palettes = _palettes;
    final brushes = _brushes;
    final shapes = _shapes;

    return AlertDialog(
      title: const Text('扩展包管理'),
      content: SizedBox(
        width: 360,
        height: 400,
        child: ListView(
          children: [
            Text(
              '导入时可自由勾选；已导入的也可随时关闭开关隐藏（不占工具栏位置）或彻底删除。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            ExpansionTile(
              dense: true,
              tilePadding: EdgeInsets.zero,
              leading: Icon(Icons.palette_outlined, color: colorScheme.primary),
              title: Text('已导入色盘（${palettes.length}）'),
              children: [
                for (final p in palettes)
                  ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.only(left: 12),
                    title: Text(p.name),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch.adaptive(
                          value: !_disabled.palettes.contains(p.name),
                          onChanged: (v) => _togglePalette(p.name, v),
                        ),
                        IconButton(
                          tooltip: '删除',
                          icon: const Icon(Icons.delete_outline, size: 18),
                          onPressed: () => setState(() {
                            final next = palettes
                              ..removeWhere((x) => x.name == p.name);
                            stows.importedPalettesJson.value =
                                SaberPack.encodePalettes(next);
                            _disabled.palettes.remove(p.name);
                            _disabled.save();
                            widget.onChanged?.call();
                          }),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            ExpansionTile(
              dense: true,
              tilePadding: EdgeInsets.zero,
              leading: Icon(Icons.brush_outlined, color: colorScheme.primary),
              title: Text('已导入笔刷（${brushes.length}）'),
              children: [
                for (final b in brushes)
                  () {
                    final key = '${b.kind}:${b.label}';
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.only(left: 12),
                      title: Text(b.label),
                      subtitle: Text(b.kind),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Switch.adaptive(
                            value: !_disabled.brushes.contains(key),
                            onChanged: (v) => _toggleBrush(key, v),
                          ),
                          IconButton(
                            tooltip: '删除',
                            icon: const Icon(Icons.delete_outline, size: 18),
                            onPressed: () => setState(() {
                              final next = brushes
                                ..removeWhere(
                                  (x) => '${x.kind}:${x.label}' == key,
                                );
                              stows.importedBrushesJson.value =
                                  SaberPack.encodeBrushes(next);
                              _disabled.brushes.remove(key);
                              _disabled.save();
                              widget.onChanged?.call();
                            }),
                          ),
                        ],
                      ),
                    );
                  }(),
              ],
            ),
            ExpansionTile(
              dense: true,
              tilePadding: EdgeInsets.zero,
              leading: Icon(
                Icons.category_outlined,
                color: colorScheme.primary,
              ),
              title: Text('自定义形状（${shapes.length}）'),
              children: [
                for (final s in shapes)
                  ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.only(left: 12),
                    title: Text(s.name),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch.adaptive(
                          value: !_disabled.shapes.contains(s.name),
                          onChanged: (v) => _toggleShape(s.name, v),
                        ),
                        IconButton(
                          tooltip: '删除',
                          icon: const Icon(Icons.delete_outline, size: 18),
                          onPressed: () => setState(() {
                            final next = shapes
                              ..removeWhere((x) => x.id == s.id);
                            stows.customShapeTemplatesJson.value =
                                SmartShapeRecognizer.encodeTemplates(next);
                            _disabled.shapes.remove(s.name);
                            _disabled.save();
                            if (ShapePen.activeCustomTemplate?.id == s.id) {
                              ShapePen.activeCustomTemplate = null;
                            }
                            widget.onChanged?.call();
                          }),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _exportCurrentPack,
          child: const Text('导出当前'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : _importPack,
          icon: _busy
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.file_open_outlined, size: 16),
          label: const Text('导入扩展包'),
        ),
      ],
    );
  }
}
