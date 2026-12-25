import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/canvas_background_preview.dart';
import 'package:saber/components/canvas/canvas_image_dialog.dart';
import 'package:saber/components/canvas/inner_canvas.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/extensions/list_extensions.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/extensions/box_fit_localized.dart';
import 'package:saber/i18n/extensions/canvas_background_pattern_localized.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:sbn/canvas_background_pattern.dart';

class EditorBottomSheet extends StatefulWidget {
  const new({
    super.key,
    required this.invert,
    required this.coreInfo,
    required this.currentPageIndex,
    required this.setBackgroundPattern,
    required this.setLineHeight,
    required this.setLineThickness,
    required this.removeBackgroundImage,
    required this.redrawImage,
    required this.clearPage,
    required this.clearAllPages,
    required this.redrawAndSave,
    required this.pickPhotos,
    required this.importPdf,
    required this.importHtml,
    required this.canRasterPdf,
    required this.getIsWatchingServer,
    required this.setIsWatchingServer,
    required this.onChangeScrollAxis,
    required this.onOpenOutline,
    this.onCustomizeAppBar,
    this.onOpenSaberPack,
    this.onImportBackgroundTemplate,
    this.onOpenPluginCenter,
  });

  final bool invert;
  final EditorCoreInfo coreInfo;
  final int? currentPageIndex;
  final void Function(CanvasBackgroundPattern) setBackgroundPattern;
  final void Function(int) setLineHeight;
  final void Function(int) setLineThickness;
  final VoidCallback removeBackgroundImage;
  final VoidCallback redrawImage;
  final VoidCallback clearPage;
  final VoidCallback clearAllPages;
  final VoidCallback redrawAndSave;
  final Future<int> Function() pickPhotos;
  final Future<bool> Function() importPdf;
  final Future<bool> Function() importHtml;
  final bool canRasterPdf;
  final bool Function() getIsWatchingServer;
  final void Function(bool) setIsWatchingServer;
  final void Function(Axis axis) onChangeScrollAxis;
  final VoidCallback onOpenOutline;
  final VoidCallback? onCustomizeAppBar;
  final VoidCallback? onOpenSaberPack;
  final VoidCallback? onImportBackgroundTemplate;
  final VoidCallback? onOpenPluginCenter;

  @override
  State<EditorBottomSheet> createState() => _EditorBottomSheetState();
}

class _EditorBottomSheetState extends State<EditorBottomSheet> {
  static const imageBoxFits = <BoxFit>[.fill, .cover, .contain];

  @override
  Widget build(BuildContext context) {
    final page = widget.coreInfo.pages.getOrNull(widget.currentPageIndex ?? -1);
    final pageSize = page?.size ?? EditorPage.defaultSize;
    final backgroundImage = page?.backgroundImage;

    final previewSize = Size(
      CanvasBackgroundPreview.fixedWidth,
      pageSize.height / pageSize.width * CanvasBackgroundPreview.fixedWidth,
    );

    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(
        // Enable drag scrolling on all devices (including mouse)
        dragDevices: PointerDeviceKind.values.toSet(),
      ),
      child: Padding(
        padding: const .symmetric(horizontal: 16),
        child: ListView(
          shrinkWrap: true,
          children: [
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                ElevatedButton(
                  onPressed: widget.coreInfo.isNotEmpty
                      ? () {
                          widget.clearPage();
                          Navigator.pop(context);
                        }
                      : null,
                  child: Wrap(
                    children: [
                      const Icon(Icons.cleaning_services),
                      const SizedBox(width: 8),
                      Text(
                        t.editor.menu.clearPage(
                          page: widget.currentPageIndex == null
                              ? '?'
                              : widget.currentPageIndex! + 1,
                          totalPages: widget.coreInfo.pages.length,
                        ),
                      ),
                    ],
                  ),
                ),
                ElevatedButton(
                  onPressed: widget.coreInfo.isNotEmpty
                      ? () {
                          widget.clearAllPages();
                          Navigator.pop(context);
                        }
                      : null,
                  child: Wrap(
                    children: [
                      const Icon(Icons.cleaning_services),
                      const SizedBox(width: 8),
                      Text(t.editor.menu.clearAllPages),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (backgroundImage != null) ...[
              Text(
                t.editor.menu.backgroundImageFit,
                style: TextTheme.of(context).titleMedium,
              ),
              SizedBox(
                height: previewSize.height,
                child: ListView.separated(
                  scrollDirection: .horizontal,
                  itemCount: imageBoxFits.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final boxFit = imageBoxFits[index];
                    return InkWell(
                      borderRadius: const .all(.circular(8)),
                      onTap: () => setState(() {
                        backgroundImage.backgroundFit = boxFit;
                        widget.redrawAndSave();
                      }),
                      child: Stack(
                        children: [
                          CanvasBackgroundPreview(
                            selected: backgroundImage.backgroundFit == boxFit,
                            invert: widget.invert,
                            backgroundColor:
                                widget.coreInfo.backgroundColor ??
                                InnerCanvas.defaultBackgroundColor,
                            backgroundPattern:
                                widget.coreInfo.backgroundPattern,
                            backgroundImage: backgroundImage,
                            overrideBoxFit: boxFit,
                            pageSize: pageSize,
                            lineHeight: widget.coreInfo.lineHeight,
                            lineThickness: widget.coreInfo.lineThickness,
                          ),
                          Positioned(
                            bottom: previewSize.height * 0.1,
                            left: 0,
                            right: 0,
                            child: Center(
                              child: _PermanentTooltip(
                                text: boxFit.localizedName,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              CanvasImageDialog(
                filePath: widget.coreInfo.filePath,
                image: backgroundImage,
                redrawImage: () => setState(() {
                  widget.redrawImage();
                }),
                isBackground: true,
                toggleAsBackground: widget.removeBackgroundImage,
                singleRow: true,
              ),
              const SizedBox(height: 16),
            ],
            Text(
              t.editor.menu.backgroundPattern,
              style: TextTheme.of(context).titleMedium,
            ),
            SizedBox(
              height: previewSize.height,
              child: ListView.separated(
                scrollDirection: .horizontal,
                itemCount: CanvasBackgroundPattern.values.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final backgroundPattern =
                      CanvasBackgroundPattern.values[index];
                  return InkWell(
                    borderRadius: const .all(.circular(8)),
                    onTap: () => setState(() {
                      widget.setBackgroundPattern(backgroundPattern);
                    }),
                    child: Stack(
                      children: [
                        CanvasBackgroundPreview(
                          selected:
                              widget.coreInfo.backgroundPattern ==
                              backgroundPattern,
                          invert: widget.invert,
                          backgroundColor:
                              widget.coreInfo.backgroundColor ??
                              InnerCanvas.defaultBackgroundColor,
                          backgroundPattern: backgroundPattern,
                          backgroundImage: null, // focus on background pattern
                          pageSize: pageSize,
                          lineHeight: widget.coreInfo.lineHeight,
                          lineThickness: widget.coreInfo.lineThickness,
                        ),
                        Positioned(
                          bottom: previewSize.height * 0.1,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: _PermanentTooltip(
                              text: backgroundPattern.localizedName,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            Text(
              t.editor.menu.lineHeight,
              style: TextTheme.of(context).titleMedium,
            ),
            Text(
              t.editor.menu.lineHeightDescription,
              style: TextTheme.of(context).bodyMedium,
            ),
            Row(
              children: [
                Text(widget.coreInfo.lineHeight.toString()),
                Expanded(
                  child: Slider(
                    value: widget.coreInfo.lineHeight.toDouble(),
                    min: 20,
                    max: 100,
                    divisions: 8,
                    onChanged: (double value) => setState(() {
                      widget.setLineHeight(value.toInt());
                    }),
                  ),
                ),
              ],
            ),
            Text(
              t.editor.menu.lineThickness,
              style: TextTheme.of(context).titleMedium,
            ),
            Text(
              t.editor.menu.lineThicknessDescription,
              style: TextTheme.of(context).bodyMedium,
            ),
            Row(
              children: [
                Text(widget.coreInfo.lineThickness.toString()),
                Expanded(
                  child: Slider(
                    value: widget.coreInfo.lineThickness.toDouble(),
                    min: 1,
                    max: 5,
                    divisions: 4,
                    onChanged: (double value) => setState(() {
                      widget.setLineThickness(value.toInt());
                    }),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              t.editor.menu.import,
              style: TextTheme.of(context).titleMedium,
            ),
            Wrap(
              spacing: 8,
              children: [
                ElevatedButton(
                  onPressed: () async {
                    final photosPicked = await widget.pickPhotos();
                    if (photosPicked > 0) {
                      if (!context.mounted) return;
                      Navigator.pop(context);
                    }
                  },
                  child: Text(t.editor.toolbar.photo),
                ),
                if (widget.canRasterPdf) ...[
                  ElevatedButton(
                    onPressed: () async {
                      final pdfImported = await widget.importPdf();
                      if (pdfImported) {
                        if (!context.mounted) return;
                        Navigator.pop(context);
                      }
                    },
                    child: const Text('PDF'),
                  ),
                  ElevatedButton(
                    onPressed: () async {
                      final htmlImported = await widget.importHtml();
                      if (htmlImported) {
                        if (!context.mounted) return;
                        Navigator.pop(context);
                      }
                    },
                    child: const Text('HTML'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            Text(
              '阅读与 S Pen（Tab S8）',
              style: TextTheme.of(context).titleMedium,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Expanded(child: Text('翻页方向')),
                SegmentedButton<Axis>(
                  segments: const [
                    ButtonSegment(
                      value: Axis.vertical,
                      label: Text('纵向'),
                      icon: Icon(Icons.swap_vert, size: 18),
                    ),
                    ButtonSegment(
                      value: Axis.horizontal,
                      label: Text('横向'),
                      icon: Icon(Icons.swap_horiz, size: 18),
                    ),
                  ],
                  selected: {stows.editorScrollAxis.value},
                  onSelectionChanged: (selection) => setState(() {
                    widget.onChangeScrollAxis(selection.first);
                  }),
                ),
              ],
            ),
            SwitchListTile.adaptive(
              contentPadding: .zero,
              value: stows.editorSoftSnap.value,
              title: const Text('轻柔页边吸附'),
              subtitle: const Text('关闭时完全自由连续滚动，可稳定停在两页之间'),
              onChanged: (value) => setState(() {
                stows.editorSoftSnap.value = value;
              }),
            ),
            SwitchListTile.adaptive(
              contentPadding: .zero,
              value: stows.editorAutoInvert.value,
              title: const Text('深色模式反色 PDF / 笔记'),
              subtitle: const Text('关闭后 PDF 保持原本白底原色，不变成黑底'),
              onChanged: (value) => setState(() {
                stows.editorAutoInvert.value = value;
                widget.redrawImage();
              }),
            ),
            const SizedBox(height: 4),
            const Text('橡皮擦模式'),
            const SizedBox(height: 6),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('局部擦除')),
                ButtonSegment(value: false, label: Text('整笔擦除')),
              ],
              selected: {stows.eraserPartialMode.value},
              onSelectionChanged: (selection) => setState(() {
                stows.eraserPartialMode.value = selection.first;
              }),
            ),
            Row(
              children: [
                Text('橡皮大小 ${stows.eraserSize.value.round()}'),
                Expanded(
                  child: Slider(
                    value: stows.eraserSize.value.clamp(4.0, 60.0),
                    min: 4,
                    max: 60,
                    divisions: 28,
                    onChanged: (value) => setState(() {
                      stows.eraserSize.value = value;
                    }),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text('S Pen 侧键行为'),
            const SizedBox(height: 6),
            SegmentedButton<SpenButtonMode>(
              segments: const [
                ButtonSegment(
                  value: SpenButtonMode.holdEraser,
                  label: Text('按住橡皮'),
                ),
                ButtonSegment(
                  value: SpenButtonMode.toggleEraser,
                  label: Text('单击切换'),
                ),
                ButtonSegment(
                  value: SpenButtonMode.disabled,
                  label: Text('关闭'),
                ),
              ],
              selected: {stows.spenButtonMode.value},
              onSelectionChanged: (selection) => setState(() {
                stows.spenButtonMode.value = selection.first;
              }),
            ),
            SwitchListTile.adaptive(
              contentPadding: .zero,
              value: stows.spenDebugLog.value,
              title: const Text('S Pen 调试日志'),
              subtitle: const Text('在 logcat 输出 SPEN_DEBUG 原始按键码'),
              onChanged: (value) => setState(() {
                stows.spenDebugLog.value = value;
              }),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.bookmarks_outlined),
                  label: Text('打开目录与书签（${widget.coreInfo.outline.length}）'),
                  onPressed: () {
                    Navigator.pop(context);
                    widget.onOpenOutline();
                  },
                ),
                if (widget.onCustomizeAppBar != null)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.tune_rounded),
                    label: const Text('自定义顶栏按钮'),
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onCustomizeAppBar?.call();
                    },
                  ),
                if (widget.onOpenSaberPack != null)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.extension_outlined),
                    label: const Text('扩展包（色盘/笔刷/形状）'),
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onOpenSaberPack?.call();
                    },
                  ),
                if (widget.onImportBackgroundTemplate != null)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.wallpaper_outlined),
                    label: const Text('导入背景模板'),
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onImportBackgroundTemplate?.call();
                    },
                  ),
                if (widget.onOpenPluginCenter != null)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.widgets_outlined),
                    label: const Text('插件中心'),
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onOpenPluginCenter?.call();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (stows.loggedIn) ...[
              StatefulBuilder(
                builder: (context, setState) {
                  final isWatchingServer = widget.getIsWatchingServer();
                  return CheckboxListTile.adaptive(
                    value: isWatchingServer,
                    title: Text(t.editor.menu.watchServer),
                    subtitle: isWatchingServer
                        ? Text(t.editor.menu.watchServerReadOnly)
                        : null,
                    onChanged: (value) => setState(() {
                      widget.setIsWatchingServer(value!);
                    }),
                  );
                },
              ),
              const SizedBox(height: 16),
            ],
          ],
        ),
      ),
    );
  }
}

class _PermanentTooltip extends StatelessWidget {
  const new({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: const .all(.circular(8)),
        color: colorScheme.surface.withValues(alpha: 0.8),
      ),
      child: Padding(
        padding: const .symmetric(horizontal: 8),
        child: Text(
          text,
          textAlign: .center,
          textWidthBasis: TextWidthBasis.longestLine,
          style: TextStyle(color: colorScheme.onSurface),
        ),
      ),
    );
  }
}
