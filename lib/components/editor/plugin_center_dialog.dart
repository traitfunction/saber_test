import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/editor/toast_bubble.dart';
import 'package:saber/data/editor/saber_plugin.dart';
import 'package:saber/data/prefs.dart';

/// Plugin Center dialog for managing & launching sandboxed L2 HTML/JS plugins.
class PluginCenterDialog extends StatefulWidget {
  const new({
    super.key,
    required this.onRunPlugin,
  });

  final Future<void> Function(SaberPlugin plugin) onRunPlugin;

  @override
  State<PluginCenterDialog> createState() => _PluginCenterDialogState();
}

class _PluginCenterDialogState extends State<PluginCenterDialog> {
  late List<SaberPlugin> _plugins = List<SaberPlugin>.from(
    SaberPlugin.decodeList(stows.installedPluginsJson.value),
  );
  var _busy = false;

  void _save() {
    stows.installedPluginsJson.value = SaberPlugin.encodeList(_plugins);
  }

  Future<void> _importHtmlPlugin() async {
    setState(() => _busy = true);
    try {
      // Use FileType.any + readAsBytes() for reliable Android SAF reading.
      final file = await FilePicker.pickFile(type: FileType.any);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      var content = utf8.decode(bytes, allowMalformed: true);
      if (content.startsWith('\uFEFF')) content = content.substring(1);
      if (content.trim().isEmpty) return;

      final plugin = SaberPlugin.fromHtmlFile(
        fileName: file.name,
        htmlContent: content,
      );
      setState(() {
        _plugins.removeWhere((p) => p.name == plugin.name);
        _plugins.insert(0, plugin);
        _save();
      });
      if (mounted) {
        ToastBubble.show(
          context,
          message: '已安装插件：${plugin.name}',
          icon: Icons.extension_outlined,
        );
      }
    } catch (e, st) {
      debugPrint('PLUGIN_DEBUG import failed: $e\n$st');
      if (mounted) {
        ToastBubble.show(
          context,
          message: '导入插件失败：$e',
          icon: Icons.error_outline,
          duration: const Duration(milliseconds: 2600),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return AlertDialog(
      title: const Text('插件中心（JS 沙盒）'),
      content: SizedBox(
        width: 360,
        height: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '导入单个 .html 插件即可扩展新功能（函数绘图 / 表格生成 / 番茄钟等），无需重编 APK。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _plugins.isEmpty
                  ? Center(
                      child: Text(
                        '暂无已安装插件\n点右下角「导入插件」选择 .html 文件',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    )
                  : ListView.separated(
                      itemCount: _plugins.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final plugin = _plugins[index];
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                          ),
                          leading: Icon(
                            Icons.widgets_outlined,
                            color: colorScheme.primary,
                          ),
                          title: Text(plugin.name),
                          subtitle: plugin.description.isNotEmpty
                              ? Text(
                                  plugin.description,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                )
                              : null,
                          onTap: () {
                            Navigator.pop(context);
                            widget.onRunPlugin(plugin);
                          },
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextButton(
                                onPressed: () {
                                  Navigator.pop(context);
                                  widget.onRunPlugin(plugin);
                                },
                                child: const Text('运行'),
                              ),
                              IconButton(
                                tooltip: '卸载插件',
                                icon: Icon(
                                  Icons.delete_outline,
                                  size: 18,
                                  color: colorScheme.error,
                                ),
                                onPressed: () => setState(() {
                                  _plugins.removeAt(index);
                                  _save();
                                }),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : _importHtmlPlugin,
          icon: const Icon(Icons.add, size: 16),
          label: const Text('导入插件'),
        ),
      ],
    );
  }
}
