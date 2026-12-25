import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/editor/toast_bubble.dart';
import 'package:saber/data/editor/pomodoro_controller.dart';
import 'package:saber/data/editor/saber_plugin.dart';
import 'package:saber/data/prefs.dart';

/// Plugin Center dialog for managing & launching sandboxed L2 HTML/JS plugins.
class PluginCenterDialog extends StatefulWidget {
  const new({
    super.key,
    required this.onRunPlugin,
    this.onOpenPomodoro,
  });

  final Future<void> Function(SaberPlugin plugin) onRunPlugin;
  final VoidCallback? onOpenPomodoro;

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

  Widget _buildPomodoroCard(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final ctrl = PomodoroController.instance;
    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        final stats = ctrl.stats();
        final mins = ctrl.remaining.inMinutes
            .remainder(60)
            .toString()
            .padLeft(2, '0');
        final secs = ctrl.remaining.inSeconds
            .remainder(60)
            .toString()
            .padLeft(2, '0');
        final subtitle = ctrl.running
            ? '运行中 $mins:$secs · 今日已学 ${stats.todayMinutes} 分钟'
            : '可拖动悬浮 · 点开放大设置 · 自动记录专注时长（今日 ${stats.todayMinutes}m）';

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                colorScheme.primaryContainer.withValues(alpha: 0.72),
                colorScheme.secondaryContainer.withValues(alpha: 0.55),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: colorScheme.primary.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.timer_outlined,
                  size: 20,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          '悬浮番茄钟',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.primary,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '内置 · 含记录',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: () {
                  Navigator.pop(context);
                  widget.onOpenPomodoro?.call();
                },
                child: Text(ctrl.visible ? '展开' : '打开'),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return AlertDialog(
      title: const Text('插件中心'),
      content: SizedBox(
        width: 372,
        height: 410,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.onOpenPomodoro != null) _buildPomodoroCard(context),
            Text(
              'JS 沙盒扩展（导入单个 .html 即可新增功能，无需重编 APK）：',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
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
