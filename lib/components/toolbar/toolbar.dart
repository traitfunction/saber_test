import 'dart:io';

import 'package:collapsible/collapsible.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:keybinder/keybinder.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/components/theming/uni_icon.dart';
import 'package:saber/components/toolbar/eraser_modal.dart';
import 'package:saber/components/toolbar/export_bar.dart';
import 'package:saber/components/toolbar/reorder_items_dialog.dart';
import 'package:saber/components/toolbar/selection_bar.dart';
import 'package:saber/components/toolbar/size_picker.dart';
import 'package:saber/components/toolbar/tool_style_bubble.dart';
import 'package:saber/components/toolbar/toolbar_bubble.dart';
import 'package:saber/components/toolbar/toolbar_button.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:saber/data/tools/eraser.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/laser_pointer.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pencil.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/data/tools/shape_pen.dart';
import 'package:saber/i18n/strings.g.dart';

class Toolbar extends StatefulWidget {
  const new({
    super.key,
    required this.readOnly,
    required this.setTool,
    required this.currentTool,
    required this.setColor,
    required this.quillFocus,
    required this.textEditing,
    required this.toggleTextEditing,
    required this.undo,
    required this.isUndoPossible,
    required this.redo,
    required this.isRedoPossible,
    required this.toggleFingerDrawing,
    required this.pickPhoto,
    required this.paste,
    required this.duplicateSelection,
    required this.deleteSelection,
    required this.exportAsSba,
    required this.exportAsPdf,
    required this.exportAsPng,
    this.clearLaserStrokes,
    this.openPluginCenter,
  });

  final bool readOnly;

  final ValueChanged<Tool> setTool;
  final Tool currentTool;
  final ValueChanged<Color> setColor;

  final ValueNotifier<QuillStruct?> quillFocus;
  final bool textEditing;
  final VoidCallback toggleTextEditing;

  final VoidCallback undo;
  final bool isUndoPossible;
  final VoidCallback redo;
  final bool isRedoPossible;

  final VoidCallback toggleFingerDrawing;

  final VoidCallback pickPhoto;

  final VoidCallback paste;

  final VoidCallback duplicateSelection;
  final VoidCallback deleteSelection;

  final Future Function(BuildContext)? exportAsSba;
  final Future Function(BuildContext)? exportAsPdf;
  final Future Function(BuildContext)? exportAsPng;
  final VoidCallback? clearLaserStrokes;
  final VoidCallback? openPluginCenter;

  @override
  State<Toolbar> createState() => _ToolbarState();

  static const _buttonPaddingHorizontal = EdgeInsets.symmetric(horizontal: 5);
  static const _buttonPaddingVertical = EdgeInsets.symmetric(vertical: 5);
}

class _ToolbarState extends State<Toolbar> {
  final toolOptionsType = ValueNotifier(ToolOptions.hide);
  final _penButtonKey = GlobalKey();
  final _pencilButtonKey = GlobalKey();
  final _highlighterButtonKey = GlobalKey();
  final _laserButtonKey = GlobalKey();
  final _shapeButtonKey = GlobalKey();
  final _eraserButtonKey = GlobalKey();
  final _exportButtonKey = GlobalKey();

  @override
  void initState() {
    _assignKeybindings();
    DynamicMaterialApp.addFullscreenListener(_setState);
    super.initState();
  }

  void _setState() => setState(() {});

  Keybinding? _ctrlF;
  Keybinding? _ctrlE;
  Keybinding? _ctrlC;
  Keybinding? _ctrlShiftS;
  Keybinding? _f11;
  Keybinding? _ctrlV;

  void _assignKeybindings() {
    _ctrlF = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyF),
    ], inclusive: true);
    _ctrlE = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyE),
    ], inclusive: true);
    _ctrlC = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyC),
    ], inclusive: true);
    _ctrlShiftS = Keybinding([
      KeyCode.ctrl,
      KeyCode.shift,
      KeyCode.from(LogicalKeyboardKey.keyS),
    ], inclusive: true);
    _f11 = Keybinding([KeyCode.from(LogicalKeyboardKey.f11)], inclusive: true);
    _ctrlV = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyV),
    ], inclusive: true);

    Keybinder.bind(_ctrlF!, widget.toggleFingerDrawing);
    Keybinder.bind(_ctrlE!, toggleEraser);
    Keybinder.bind(_ctrlC!, _openActiveToolColorBubble);
    Keybinder.bind(_ctrlShiftS!, _openExportBubble);
    Keybinder.bind(_f11!, toggleFullscreen);
    Keybinder.bind(_ctrlV!, widget.paste);
  }

  void _removeKeybindings() {
    if (_ctrlF != null) Keybinder.remove(_ctrlF!);
    if (_ctrlE != null) Keybinder.remove(_ctrlE!);
    if (_ctrlC != null) Keybinder.remove(_ctrlC!);
    if (_ctrlShiftS != null) Keybinder.remove(_ctrlShiftS!);
    if (_f11 != null) Keybinder.remove(_f11!);
    if (_ctrlV != null) Keybinder.remove(_ctrlV!);
  }

  void _openToolBubble(GlobalKey key, ToolBubbleKind kind) {
    final anchorContext = key.currentContext ?? context;
    ToolbarBubble.show(
      context: context,
      anchorContext: anchorContext,
      maxWidth: kind == ToolBubbleKind.shape ? 364 : 344,
      estimatedHeight: kind == ToolBubbleKind.laser
          ? 410
          : kind == ToolBubbleKind.shape
          ? 430
          : 350,
      builder: (_) => ToolStyleBubble(
        kind: kind,
        onPenChanged: widget.setTool,
        onClearLaser: kind == ToolBubbleKind.laser
            ? widget.clearLaserStrokes
            : null,
        onUiUpdated: () {
          if (mounted) setState(() {});
        },
      ),
    );
  }

  void _openActiveToolColorBubble() {
    if (widget.currentTool == Pencil.currentPencil) {
      _openToolBubble(_pencilButtonKey, ToolBubbleKind.pencil);
    } else if (widget.currentTool == Highlighter.currentHighlighter) {
      _openToolBubble(_highlighterButtonKey, ToolBubbleKind.highlighter);
    } else if (widget.currentTool == LaserPointer.currentLaserPointer) {
      _openToolBubble(_laserButtonKey, ToolBubbleKind.laser);
    } else if (widget.currentTool is ShapePen) {
      _openToolBubble(_shapeButtonKey, ToolBubbleKind.shape);
    } else {
      _openToolBubble(_penButtonKey, ToolBubbleKind.pen);
    }
  }

  void _openExportBubble() {
    final anchorContext = _exportButtonKey.currentContext ?? context;
    ToolbarBubble.show(
      context: context,
      anchorContext: anchorContext,
      maxWidth: 280,
      estimatedHeight: 90,
      builder: (bubbleContext) => ExportBar(
        axis: .horizontal,
        toggleExportBar: () => Navigator.of(bubbleContext).pop(),
        exportAsSba: widget.exportAsSba,
        exportAsPdf: widget.exportAsPdf,
        exportAsPng: widget.exportAsPng,
      ),
    );
  }

  void _openEraserBubble() {
    final anchorContext = _eraserButtonKey.currentContext ?? context;
    EraserModal.showBubble(
      context: context,
      anchorContext: anchorContext,
      onEraserChanged: widget.setTool,
    );
  }

  void toggleEraser() {
    toolOptionsType.value = .hide;
    if (widget.currentTool is Eraser) {
      _openEraserBubble();
    } else {
      widget.setTool(Eraser());
    }
  }

  void toggleFullscreen() async {
    DynamicMaterialApp.setFullscreen(
      !DynamicMaterialApp.isFullscreen,
      updateSystem: true,
    );
  }

  static const _defaultToolbarOrder = <String>[
    'pen',
    'pencil',
    'highlighter',
    'shape',
    'laser',
    'select',
    'eraser',
    'photo',
    'paste',
    'text',
    'plugins',
    'finger',
    'fullscreen',
    'undo',
    'redo',
    'export',
  ];

  Future<void> _openCustomizeToolbarDialog() async {
    final layout = parseOrderedLayout(
      stows.toolbarLayoutJson.value,
      _defaultToolbarOrder,
    );
    final meta = <String, (String, IconData)>{
      'pen': ('钢笔', Icons.edit),
      'pencil': ('铅笔', Icons.draw_outlined),
      'highlighter': ('荧光笔', Icons.border_color_outlined),
      'shape': ('形状画笔', Icons.category_outlined),
      'laser': ('激光笔', Symbols.stylus_laser_pointer),
      'select': ('套索选择', CupertinoIcons.lasso),
      'eraser': ('橡皮擦', Icons.auto_fix_normal),
      'photo': ('插入图片', Icons.photo),
      'paste': ('粘贴', Icons.content_paste),
      'text': ('文字', Icons.text_fields),
      'plugins': ('插件中心', Icons.widgets_outlined),
      'finger': ('手指书写', CupertinoIcons.hand_draw),
      'fullscreen': ('全屏', Icons.fullscreen),
      'undo': ('撤销', Icons.undo),
      'redo': ('重做', Icons.redo),
      'export': ('导出/分享', Icons.share),
    };
    final result = await showReorderItemsDialog(
      context: context,
      title: '自定义工具栏',
      hintText: '自由拖动笔具与功能区顺序，开关控制是否显示',
      allowHide: true,
      defaultOrder: _defaultToolbarOrder,
      initialHidden: layout.hidden,
      items: [
        for (final id in layout.order)
          ReorderableItemSpec(
            id: id,
            label: meta[id]!.$1,
            icon: meta[id]!.$2,
          ),
      ],
    );
    if (result == null || !mounted) return;
    setState(() {
      stows.toolbarLayoutJson.value = encodeOrderedLayout(result);
    });
  }

  Widget _ringToolButton({
    required GlobalKey buttonKey,
    required String tooltip,
    required bool selected,
    required bool enabled,
    required Color ringColor,
    required VoidCallback onTap,
    required VoidCallback onLongPress,
    required EdgeInsets padding,
    required Widget icon,
  }) {
    final opaqueRing = ringColor.withAlpha(0xFF);
    final size = selected ? 42.0 : 36.0;
    return GestureDetector(
      key: buttonKey,
      onLongPress: enabled ? onLongPress : null,
      child: Padding(
        padding: padding,
        child: Tooltip(
          message: tooltip,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: enabled ? onTap : null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOutCubic,
                  width: size,
                  height: size,
                  transform: Matrix4.translationValues(0, selected ? -2 : 0, 0),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected
                        ? opaqueRing.withValues(alpha: 0.24)
                        : Colors.transparent,
                    border: Border.all(
                      color: enabled
                          ? opaqueRing.withValues(alpha: selected ? 1.0 : 0.48)
                          : opaqueRing.withValues(alpha: 0.22),
                      width: selected ? 3.0 : 1.5,
                    ),
                    boxShadow: selected && enabled
                        ? [
                            BoxShadow(
                              color: opaqueRing.withValues(alpha: 0.38),
                              blurRadius: 8,
                              spreadRadius: 0.5,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Center(
                    child: IconTheme.merge(
                      data: IconThemeData(
                        color: selected
                            ? opaqueRing
                            : opaqueRing.withValues(
                                alpha: enabled ? 0.72 : 0.3,
                              ),
                      ),
                      child: icon,
                    ),
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  margin: const EdgeInsets.only(top: 2),
                  width: selected ? 14 : 0,
                  height: 3,
                  decoration: BoxDecoration(
                    color: selected && enabled
                        ? opaqueRing
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isToolbarVertical =
        stows.editorToolbarAlignment.value == .left ||
        stows.editorToolbarAlignment.value == .right;
    final buttonPadding = isToolbarVertical
        ? Toolbar._buttonPaddingVertical
        : Toolbar._buttonPaddingHorizontal;

    if (widget.currentTool == Select.currentSelect) {
      toolOptionsType.value = Select.currentSelect.doneSelecting
          ? .select
          : .hide;
    }

    final isPenSelected =
        widget.currentTool == Pen.currentPen &&
        widget.currentTool is! ShapePen;
    final isPencilSelected = widget.currentTool == Pencil.currentPencil;
    final isHighlighterSelected =
        widget.currentTool == Highlighter.currentHighlighter;
    final isShapeSelected = widget.currentTool is ShapePen;
    final isLaserSelected =
        widget.currentTool == LaserPointer.currentLaserPointer;

    final layout = parseOrderedLayout(
      stows.toolbarLayoutJson.value,
      _defaultToolbarOrder,
    );
    final toolWidgets = <String, Widget>{
      'pen': _ringToolButton(
        buttonKey: _penButtonKey,
        tooltip: '${Pen.currentPen.name}（再点或长按换笔刷/颜色）',
        selected: isPenSelected,
        enabled: !widget.readOnly,
        ringColor: Pen.currentPen.color,
        padding: buttonPadding,
        onTap: () {
          if (isPenSelected) {
            _openToolBubble(_penButtonKey, ToolBubbleKind.pen);
          } else {
            toolOptionsType.value = .hide;
            widget.setTool(Pen.currentPen);
          }
        },
        onLongPress: () {
          widget.setTool(Pen.currentPen);
          _openToolBubble(_penButtonKey, ToolBubbleKind.pen);
        },
        icon: UniIcon(Pen.currentPen.icon, size: 16),
      ),
      'pencil': _ringToolButton(
        buttonKey: _pencilButtonKey,
        tooltip: '${t.editor.pens.pencil}（再点或长按换样式/颜色）',
        selected: isPencilSelected,
        enabled: !widget.readOnly,
        ringColor: Pencil.currentPencil.color,
        padding: buttonPadding,
        onTap: () {
          if (isPencilSelected) {
            _openToolBubble(_pencilButtonKey, ToolBubbleKind.pencil);
          } else {
            toolOptionsType.value = .hide;
            widget.setTool(Pencil.currentPencil);
          }
        },
        onLongPress: () {
          widget.setTool(Pencil.currentPencil);
          _openToolBubble(_pencilButtonKey, ToolBubbleKind.pencil);
        },
        icon: const FaIcon(Pencil.pencilIcon, size: 15),
      ),
      'highlighter': _ringToolButton(
        buttonKey: _highlighterButtonKey,
        tooltip: '${t.editor.pens.highlighter}（再点或长按换样式/颜色）',
        selected: isHighlighterSelected,
        enabled: !widget.readOnly,
        ringColor: Highlighter.currentHighlighter.color,
        padding: buttonPadding,
        onTap: () {
          if (isHighlighterSelected) {
            _openToolBubble(_highlighterButtonKey, ToolBubbleKind.highlighter);
          } else {
            toolOptionsType.value = .hide;
            widget.setTool(Highlighter.currentHighlighter);
          }
        },
        onLongPress: () {
          widget.setTool(Highlighter.currentHighlighter);
          _openToolBubble(_highlighterButtonKey, ToolBubbleKind.highlighter);
        },
        icon: const FaIcon(Highlighter.highlighterIcon, size: 15),
      ),
      'shape': _ringToolButton(
        buttonKey: _shapeButtonKey,
        tooltip: '形状画笔（${ShapePen.activeCustomTemplate?.name ?? ShapePen.activePreset.label}，再点或长按换形状/颜色）',
        selected: isShapeSelected,
        enabled: !widget.readOnly,
        ringColor: ShapePen.currentShapePen.color,
        padding: buttonPadding,
        onTap: () {
          if (isShapeSelected) {
            _openToolBubble(_shapeButtonKey, ToolBubbleKind.shape);
          } else {
            toolOptionsType.value = .hide;
            widget.setTool(ShapePen.currentShapePen);
          }
        },
        onLongPress: () {
          widget.setTool(ShapePen.currentShapePen);
          _openToolBubble(_shapeButtonKey, ToolBubbleKind.shape);
        },
        icon: Icon(ShapePen.activePreset.icon, size: 17),
      ),
      'laser': _ringToolButton(
        buttonKey: _laserButtonKey,
        tooltip: '${t.editor.pens.laserPointer}（再点或长按换模式/颜色）',
        selected: isLaserSelected,
        enabled: true,
        ringColor: LaserPointer.currentLaserPointer.color,
        padding: buttonPadding,
        onTap: () {
          if (isLaserSelected) {
            _openToolBubble(_laserButtonKey, ToolBubbleKind.laser);
          } else {
            toolOptionsType.value = .hide;
            widget.setTool(LaserPointer.currentLaserPointer);
          }
        },
        onLongPress: () {
          widget.setTool(LaserPointer.currentLaserPointer);
          _openToolBubble(_laserButtonKey, ToolBubbleKind.laser);
        },
        icon: const Icon(Symbols.stylus_laser_pointer, size: 18),
      ),
      'select': ToolbarIconButton(
        tooltip: t.editor.toolbar.select,
        selected: widget.currentTool is Select,
        enabled: !widget.readOnly,
        onPressed: () {
          toolOptionsType.value = .hide;
          widget.setTool(Select.currentSelect);
        },
        padding: buttonPadding,
        child: Icon(
          CupertinoIcons.lasso,
          shadows: !widget.readOnly
              ? [
                  BoxShadow(
                    color: colorScheme.primary,
                    blurRadius: 0.1,
                    spreadRadius: 10,
                    blurStyle: BlurStyle.solid,
                  ),
                ]
              : null,
        ),
      ),
      'eraser': GestureDetector(
        key: _eraserButtonKey,
        onLongPress: widget.readOnly
            ? null
            : () {
                if (widget.currentTool is! Eraser) {
                  widget.setTool(Eraser());
                }
                _openEraserBubble();
              },
        child: ToolbarIconButton(
          tooltip: t.editor.toolbar.toggleEraser,
          selected: widget.currentTool is Eraser,
          enabled: !widget.readOnly,
          onPressed: toggleEraser,
          padding: buttonPadding,
          child: const FaIcon(FontAwesomeIcons.eraser, size: 16),
        ),
      ),
      'photo': ToolbarIconButton(
        tooltip: t.editor.toolbar.photo,
        enabled: !widget.readOnly,
        onPressed: widget.pickPhoto,
        padding: buttonPadding,
        child: const AdaptiveIcon(
          icon: Icons.photo,
          cupertinoIcon: CupertinoIcons.photo,
        ),
      ),
      'paste': ToolbarIconButton(
        tooltip: '粘贴图片/截图',
        enabled: !widget.readOnly,
        onPressed: widget.paste,
        padding: buttonPadding,
        child: const Icon(Icons.content_paste, size: 19),
      ),
      'text': ToolbarIconButton(
        tooltip: t.editor.toolbar.text,
        selected: widget.textEditing,
        enabled: !widget.readOnly,
        onPressed: widget.toggleTextEditing,
        padding: buttonPadding,
        child: const AdaptiveIcon(
          icon: Icons.text_fields,
          cupertinoIcon: CupertinoIcons.text_cursor,
        ),
      ),
      if (widget.openPluginCenter != null)
        'plugins': ToolbarIconButton(
          tooltip: '插件中心',
          enabled: true,
          onPressed: widget.openPluginCenter,
          padding: buttonPadding,
          child: const Icon(Icons.widgets_outlined, size: 19),
        ),
      if (!stows.hideFingerDrawingToggle.value)
        'finger': ValueListenableBuilder(
          valueListenable: stows.editorFingerDrawing,
          builder: (context, value, child) {
            return ToolbarIconButton(
              tooltip: t.editor.toolbar.toggleFingerDrawing,
              selected: value,
              enabled: !widget.readOnly,
              onPressed: widget.toggleFingerDrawing,
              padding: buttonPadding,
              child: const Icon(CupertinoIcons.hand_draw),
            );
          },
        ),
      'fullscreen': ToolbarIconButton(
        tooltip: t.editor.toolbar.fullscreen,
        selected: DynamicMaterialApp.isFullscreen,
        enabled: !widget.readOnly,
        onPressed: toggleFullscreen,
        padding: buttonPadding,
        child: AdaptiveIcon(
          icon: DynamicMaterialApp.isFullscreen
              ? Icons.fullscreen_exit
              : Icons.fullscreen,
          cupertinoIcon: DynamicMaterialApp.isFullscreen
              ? CupertinoIcons.fullscreen_exit
              : CupertinoIcons.fullscreen,
        ),
      ),
      'undo': ToolbarIconButton(
        tooltip: t.editor.toolbar.undo,
        enabled: !widget.readOnly && widget.isUndoPossible,
        onPressed: widget.undo,
        padding: buttonPadding,
        child: const AdaptiveIcon(
          icon: Icons.undo,
          cupertinoIcon: CupertinoIcons.arrow_uturn_left,
        ),
      ),
      'redo': ToolbarIconButton(
        tooltip: t.editor.toolbar.redo,
        enabled: !widget.readOnly && widget.isRedoPossible,
        onPressed: widget.redo,
        padding: buttonPadding,
        child: const AdaptiveIcon(
          icon: Icons.redo,
          cupertinoIcon: CupertinoIcons.arrow_uturn_right,
        ),
      ),
      'export': ToolbarIconButton(
        key: _exportButtonKey,
        tooltip: t.editor.toolbar.export,
        selected: false,
        enabled: !widget.readOnly,
        onPressed: _openExportBubble,
        padding: buttonPadding,
        child: const AdaptiveIcon(
          icon: Icons.share,
          cupertinoIcon: CupertinoIcons.share,
        ),
      ),
    };

    final orderedChildren = <Widget>[
      for (final id in layout.order)
        if (!layout.hidden.contains(id) && toolWidgets.containsKey(id))
          toolWidgets[id]!,
      SizedBox(
        width: isToolbarVertical ? 22 : 10,
        height: isToolbarVertical ? 10 : 22,
        child: Center(
          child: Container(
            width: isToolbarVertical ? 18 : 1,
            height: isToolbarVertical ? 1 : 18,
            color: colorScheme.outlineVariant,
          ),
        ),
      ),
      ToolbarIconButton(
        tooltip: '自定义工具栏顺序与显隐',
        onPressed: _openCustomizeToolbarDialog,
        padding: buttonPadding,
        child: const Icon(Icons.tune_rounded, size: 18),
      ),
    ];

    final bars = <Widget>[
      ValueListenableBuilder(
        valueListenable: toolOptionsType,
        builder: (context, toolOptionsType, _) {
          return Collapsible(
            axis: isToolbarVertical ? .horizontal : .vertical,
            maintainState: true,
            collapsed: toolOptionsType != .select,
            child: toolOptionsType == .select
                ? SelectionBar(
                    duplicateSelection: widget.duplicateSelection,
                    deleteSelection: widget.deleteSelection,
                  )
                : const SizedBox.square(dimension: SizePicker.smallLength),
          );
        },
      ),
      ValueListenableBuilder(
        valueListenable: widget.quillFocus,
        builder: (context, quill, _) {
          final baseButtonStyle =
              IconButtonTheme.of(context).style ?? const ButtonStyle();
          final iconTheme = QuillIconTheme(
            iconButtonUnselectedData: IconButtonData(
              style: baseButtonStyle.copyWith(
                backgroundColor: WidgetStateProperty.all(Colors.transparent),
                foregroundColor: WidgetStateProperty.all(colorScheme.primary),
              ),
            ),
            iconButtonSelectedData: IconButtonData(
              style: baseButtonStyle.copyWith(
                backgroundColor: WidgetStateProperty.all(colorScheme.primary),
                foregroundColor: WidgetStateProperty.all(colorScheme.onPrimary),
              ),
            ),
          );
          return Collapsible(
            axis: isToolbarVertical ? .horizontal : .vertical,
            maintainState: false,
            collapsed: !widget.textEditing || quill == null,
            child: quill != null
                ? QuillSimpleToolbar(
                    controller: quill.controller,
                    config: QuillSimpleToolbarConfig(
                      axis: isToolbarVertical ? .vertical : .horizontal,
                      buttonOptions: QuillSimpleToolbarButtonOptions(
                        base: QuillToolbarBaseButtonOptions(
                          iconTheme: iconTheme,
                        ),
                      ),
                      multiRowsDisplay: !Platform.isAndroid && !Platform.isIOS,
                      showUndo: false,
                      showRedo: false,
                      showFontSize: false,
                      showFontFamily: false,
                      showClearFormat: false,
                    ),
                  )
                : const SizedBox.shrink(),
          );
        },
      ),
      Center(
        child: SingleChildScrollView(
          scrollDirection: isToolbarVertical ? .vertical : .horizontal,
          padding: const .symmetric(horizontal: 8, vertical: 6),
          child: Flex(
            direction: isToolbarVertical ? .vertical : .horizontal,
            mainAxisSize: .min,
            crossAxisAlignment: .center,
            children: orderedChildren,
          ),
        ),
      ),
    ];

    return Flex(
      direction: isToolbarVertical ? .horizontal : .vertical,
      textDirection: switch (stows.editorToolbarAlignment.value) {
        .left => .rtl,
        .right => .ltr,
        _ => null,
      },
      verticalDirection: switch (stows.editorToolbarAlignment.value) {
        .down => .down,
        .up => .up,
        _ => .down,
      },
      children: bars,
    );
  }

  @override
  void dispose() {
    DynamicMaterialApp.removeFullscreenListener(_setState);
    DynamicMaterialApp.setFullscreen(false, updateSystem: true);
    _removeKeybindings();
    super.dispose();
  }
}

enum ToolOptions { hide, pen, highlighter, pencil, select }
