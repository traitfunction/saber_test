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
import 'package:saber/components/toolbar/eraser_modal.dart';
import 'package:saber/components/toolbar/export_bar.dart';
import 'package:saber/components/toolbar/pen_slot_bubble.dart';
import 'package:saber/components/toolbar/selection_bar.dart';
import 'package:saber/components/toolbar/size_picker.dart';
import 'package:saber/components/toolbar/toolbar_bubble.dart';
import 'package:saber/components/toolbar/toolbar_button.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:saber/data/tools/eraser.dart';
import 'package:saber/data/tools/laser_pointer.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pen_slot.dart';
import 'package:saber/data/tools/select.dart';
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

  @override
  State<Toolbar> createState() => _ToolbarState();

  static const _buttonPaddingHorizontal = EdgeInsets.symmetric(horizontal: 6);
  static const _buttonPaddingVertical = EdgeInsets.symmetric(vertical: 6);
}

class _ToolbarState extends State<Toolbar> {
  ValueNotifier<ToolOptions> toolOptionsType = ValueNotifier(ToolOptions.hide);
  final _eraserButtonKey = GlobalKey();
  final _exportButtonKey = GlobalKey();

  late final _penSlots = PenSlot.decodeList(stows.penSlotsJson.value);
  String? _activeSlotId;
  final _slotKeys = <String, GlobalKey>{};

  GlobalKey _keyForSlot(String id) =>
      _slotKeys.putIfAbsent(id, () => GlobalKey());

  void _savePenSlots() {
    stows.penSlotsJson.value = PenSlot.encodeList(_penSlots);
  }

  void _activateSlot(PenSlot slot) {
    _activeSlotId = slot.id;
    toolOptionsType.value = .hide;
    widget.setTool(slot.toPen());
    setState(() {});
  }

  void _openSlotBubble(PenSlot slot) {
    final anchorContext = _keyForSlot(slot.id).currentContext ?? context;
    ToolbarBubble.show(
      context: context,
      anchorContext: anchorContext,
      maxWidth: 344,
      estimatedHeight: 340,
      builder: (bubbleContext) => PenSlotBubble(
        slot: slot,
        canDelete: _penSlots.length > 1,
        onChanged: (updated) {
          _savePenSlots();
          if (_activeSlotId == updated.id) {
            widget.setTool(updated.toPen());
          }
          if (mounted) setState(() {});
        },
        onDelete: () {
          Navigator.of(bubbleContext).pop();
          setState(() {
            _penSlots.removeWhere((s) => s.id == slot.id);
            _slotKeys.remove(slot.id);
            if (_activeSlotId == slot.id) _activeSlotId = null;
            _savePenSlots();
          });
        },
      ),
    );
  }

  void _addPenSlot() {
    if (_penSlots.length >= 8) return;
    final newSlot = PenSlot(
      id: 'slot_${DateTime.now().microsecondsSinceEpoch}',
      brush: PenBrushPreset.ballpoint,
      colorValue: 0xFF188038,
      size: 3.5,
      pressureEnabled: false,
    );
    setState(() {
      _penSlots.add(newSlot);
      _savePenSlots();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openSlotBubble(newSlot);
    });
  }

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
    Keybinder.bind(_ctrlC!, toggleColorOptions);
    Keybinder.bind(_ctrlShiftS!, toggleExportBar);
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

  void toggleColorOptions() {
    // Open the active pen slot bubble directly (color lives inside each pen's bubble).
    if (_activeSlotId != null) {
      final slot = _penSlots.where((s) => s.id == _activeSlotId).firstOrNull;
      if (slot != null) {
        _openSlotBubble(slot);
        return;
      }
    }
    if (_penSlots.isNotEmpty) {
      _activateSlot(_penSlots.first);
      _openSlotBubble(_penSlots.first);
    }
  }

  void toggleExportBar() {
    _openExportBubble();
  }

  void toggleFullscreen() async {
    DynamicMaterialApp.setFullscreen(
      !DynamicMaterialApp.isFullscreen,
      updateSystem: true,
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
      // Enable selection bar only when selection is done
      toolOptionsType.value = Select.currentSelect.doneSelecting
          ? .select
          : .hide;
    }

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
                      // scrollable on Android and iOS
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
          padding: const .symmetric(horizontal: 6, vertical: 6),
          child: Flex(
            direction: isToolbarVertical ? .vertical : .horizontal,
            mainAxisSize: .min,
            crossAxisAlignment: .center,
            children: [
              // Independent multi-pen slots: brush + color + size live inside each bubble.
              for (final slot in _penSlots)
                GestureDetector(
                  key: _keyForSlot(slot.id),
                  onLongPress: widget.readOnly
                      ? null
                      : () {
                          _activateSlot(slot);
                          _openSlotBubble(slot);
                        },
                  child: Padding(
                    padding: buttonPadding,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: widget.readOnly
                          ? null
                          : () {
                              if (_activeSlotId == slot.id &&
                                  widget.currentTool is Pen) {
                                _openSlotBubble(slot);
                              } else {
                                _activateSlot(slot);
                              }
                            },
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _activeSlotId == slot.id &&
                                  widget.currentTool is Pen
                              ? colorScheme.primaryContainer
                              : Colors.transparent,
                          border: Border.all(
                            color: _activeSlotId == slot.id &&
                                    widget.currentTool is Pen
                                ? colorScheme.primary
                                : Colors.transparent,
                            width: 1.8,
                          ),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Container(
                              width: (slot.size *
                                      (slot.brush.isHighlighter ? 0.36 : 2.1))
                                  .clamp(9.0, 20.0),
                              height: (slot.size *
                                      (slot.brush.isHighlighter ? 0.36 : 2.1))
                                  .clamp(9.0, 20.0),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Color(slot.colorValue).withAlpha(
                                  slot.brush.isHighlighter ? 190 : 255,
                                ),
                                border: Border.all(color: Colors.black26),
                              ),
                            ),
                            Positioned(
                              right: 1,
                              bottom: 1,
                              child: Icon(
                                slot.brush.icon,
                                size: 10,
                                color: colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (_penSlots.length < 8)
                ToolbarIconButton(
                  tooltip: '新增独立笔槽',
                  enabled: !widget.readOnly,
                  onPressed: _addPenSlot,
                  padding: buttonPadding,
                  child: const Icon(Icons.add_circle_outline, size: 18),
                ),
              ToolbarIconButton(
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
              ToolbarIconButton(
                tooltip: t.editor.pens.laserPointer,
                selected:
                    widget.currentTool == LaserPointer.currentLaserPointer,
                enabled: true, // even in read-only mode
                onPressed: () {
                  toolOptionsType.value = .hide;
                  widget.setTool(LaserPointer.currentLaserPointer);
                },
                padding: buttonPadding,
                child: const Icon(Symbols.stylus_laser_pointer),
              ),
              GestureDetector(
                key: _eraserButtonKey,
                onLongPress: widget.readOnly ? null : () {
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
              ToolbarIconButton(
                tooltip: t.editor.toolbar.photo,
                enabled: !widget.readOnly,
                onPressed: widget.pickPhoto,
                padding: buttonPadding,
                child: const AdaptiveIcon(
                  icon: Icons.photo,
                  cupertinoIcon: CupertinoIcons.photo,
                ),
              ),
              ToolbarIconButton(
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
              if (!stows.hideFingerDrawingToggle.value)
                ValueListenableBuilder(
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
              ToolbarIconButton(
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
              Flex(
                direction: isToolbarVertical ? .vertical : .horizontal,
                mainAxisSize: .min,
                children: [
                  ToolbarIconButton(
                    tooltip: t.editor.toolbar.undo,
                    enabled: !widget.readOnly && widget.isUndoPossible,
                    onPressed: widget.undo,
                    padding: buttonPadding,
                    child: const AdaptiveIcon(
                      icon: Icons.undo,
                      cupertinoIcon: CupertinoIcons.arrow_uturn_left,
                    ),
                  ),
                  ToolbarIconButton(
                    tooltip: t.editor.toolbar.redo,
                    enabled: !widget.readOnly && widget.isRedoPossible,
                    onPressed: widget.redo,
                    padding: buttonPadding,
                    child: const AdaptiveIcon(
                      icon: Icons.redo,
                      cupertinoIcon: CupertinoIcons.arrow_uturn_right,
                    ),
                  ),
                ],
              ),
              ToolbarIconButton(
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
            ],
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
