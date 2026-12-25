import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/editor/toast_bubble.dart';
import 'package:saber/data/editor/saber_pack.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/smart_shape_recognizer.dart';

/// Management dialog for importing/exporting incremental `.saberpack.json`
/// extension packs (palettes, custom colors, brush presets, `$P` shape
/// templates, and toolbar/AppBar layout presets) without recompiling the APK.
class SaberPackDialog extends StatefulWidget {
  const new({super.key, this.onChanged});

  final VoidCallback? onChanged;

  @override
  State<SaberPackDialog> createState() => _SaberPackDialogState();
}

class _SaberPackDialogState extends State<SaberPackDialog> {
  var _busy = false;

  int get _paletteCount =>
      SaberPack.decodePalettes(stows.importedPalettesJson.value).length;
  int get _brushCount =>
      SaberPack.decodeBrushes(stows.importedBrushesJson.value).length;
  int get _shapeCount =>
      SmartShapeRecognizer.decodeTemplates(
        stows.customShapeTemplatesJson.value,
      ).length;

  Future<void> _importPack() async {
    setState(() => _busy = true);
    try {
      // Use FileType.any on Android because `.saberpack` has no standard
      // MimeTypeMap entry and causes file_picker custom filters to throw.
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
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('导入「${pack.name}」'),
          content: Text('包含：${pack.summaryText()}\n\n同名色盘/笔刷将自动更新，不会覆盖原有内置项。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('确认导入'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;

      _mergePackIntoStows(pack);
      widget.onChanged?.call();
      setState(() {});
      ToastBubble.show(
        context,
        message: '已导入：${pack.summaryText()}',
        icon: Icons.check_circle_outline,
        duration: const Duration(milliseconds: 2200),
      );
    } catch (e) {
      if (mounted) {
        ToastBubble.show(
          context,
          message: '导入失败：$e',
          icon: Icons.error_outline,
          duration: const Duration(milliseconds: 2000),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _mergePackIntoStows(SaberPack pack) {
    if (pack.palettes.isNotEmpty) {
      final existing = SaberPack.decodePalettes(
        stows.importedPalettesJson.value,
      );
      final map = {for (final p in existing) p.name: p};
      for (final p in pack.palettes) {
        map[p.name] = p;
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
      final existing = SaberPack.decodeBrushes(stows.importedBrushesJson.value);
      final map = {for (final b in existing) '${b.kind}:${b.label}': b};
      for (final b in pack.brushes) {
        map['${b.kind}:${b.label}'] = b;
      }
      stows.importedBrushesJson.value = SaberPack.encodeBrushes(
        map.values.toList(),
      );
    }

    if (pack.shapes.isNotEmpty) {
      final existing = SmartShapeRecognizer.decodeTemplates(
        stows.customShapeTemplatesJson.value,
      );
      final merged = [...pack.shapes, ...existing];
      if (merged.length > 60) {
        merged.removeRange(60, merged.length);
      }
      stows.customShapeTemplatesJson.value =
          SmartShapeRecognizer.encodeTemplates(merged);
    }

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
        palettes: SaberPack.decodePalettes(stows.importedPalettesJson.value),
        customColors: customColors,
        brushes: SaberPack.decodeBrushes(stows.importedBrushesJson.value),
        shapes: SmartShapeRecognizer.decodeTemplates(
          stows.customShapeTemplatesJson.value,
        ),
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

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return AlertDialog(
      title: const Text('扩展包（免重编增量更新）'),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '导入 .json / .saberpack.json 即可随时添加新配色方案、笔刷参数、自定义形状和工具栏布局，无需重新编译 APK。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            _statRow(
              context,
              icon: Icons.palette_outlined,
              label: '已导入色盘',
              count: _paletteCount,
              onClear: _paletteCount == 0
                  ? null
                  : () => setState(() {
                      stows.importedPalettesJson.value = '';
                      widget.onChanged?.call();
                    }),
            ),
            _statRow(
              context,
              icon: Icons.brush_outlined,
              label: '已导入笔刷',
              count: _brushCount,
              onClear: _brushCount == 0
                  ? null
                  : () => setState(() {
                      stows.importedBrushesJson.value = '';
                      widget.onChanged?.call();
                    }),
            ),
            _statRow(
              context,
              icon: Icons.category_outlined,
              label: '自定义形状模板',
              count: _shapeCount,
              onClear: _shapeCount == 0
                  ? null
                  : () => setState(() {
                      stows.customShapeTemplatesJson.value = '';
                      widget.onChanged?.call();
                    }),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _exportCurrentPack,
          child: const Text('导出当前配置'),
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

  Widget _statRow(
    BuildContext context, {
    required IconData icon,
    required String label,
    required int count,
    VoidCallback? onClear,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: ColorScheme.of(context).primary),
          const SizedBox(width: 8),
          Expanded(child: Text('$label：$count')),
          if (onClear != null)
            TextButton(
              onPressed: onClear,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('清空'),
            ),
        ],
      ),
    );
  }
}
