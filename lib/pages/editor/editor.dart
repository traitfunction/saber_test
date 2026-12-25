import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show max, min;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:collapsible/collapsible.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as flutter_quill;
import 'package:keybinder/keybinder.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/canvas.dart';
import 'package:saber/components/canvas/canvas_gesture_detector.dart';
import 'package:saber/components/canvas/canvas_image.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/save_indicator.dart';
import 'package:saber/components/editor/eraser_cursor_overlay.dart';
import 'package:saber/components/editor/floating_pomodoro_overlay.dart';
import 'package:saber/components/editor/html_import_dialog.dart';
import 'package:saber/components/editor/outline_sheet.dart';
import 'package:saber/components/editor/pdf_link_notification.dart';
import 'package:saber/components/editor/plugin_center_dialog.dart';
import 'package:saber/components/editor/read_only_banner.dart';
import 'package:saber/components/editor/region_capture_overlay.dart';
import 'package:saber/components/editor/saber_pack_dialog.dart';
import 'package:saber/components/editor/shape_preview_overlay.dart';
import 'package:saber/components/editor/toast_bubble.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/toolbar/editor_bottom_sheet.dart';
import 'package:saber/components/toolbar/editor_page_manager.dart';
import 'package:saber/components/toolbar/reorder_items_dialog.dart';
import 'package:saber/components/toolbar/toolbar.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/editor_exporter.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/editor/html_import_helper.dart';
import 'package:saber/data/editor/note_outline.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/editor/pomodoro_controller.dart';
import 'package:saber/data/editor/saber_plugin.dart';
import 'package:saber/data/extensions/change_notifier_extensions.dart';
import 'package:saber/data/extensions/matrix4_extensions.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/nextcloud/saber_syncer.dart';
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
import 'package:saber/pages/home/whiteboard.dart';
import 'package:sbn/change.dart';
import 'package:super_clipboard/super_clipboard.dart';

class const _PhotoInfo(final Uint8List bytes, final String extension);

class Editor extends StatefulWidget {
  new({super.key, String? path, this.customTitle, this.pdfPath, this.htmlPath})
    : initialPath = path != null
          ? Future.value(path)
          : FileManager.newFilePath('/'),
      needsNaming = path == null;

  final Future<String> initialPath;
  final bool needsNaming;

  final String? customTitle;
  final String? pdfPath;
  final String? htmlPath;

  /// The file extension used by the app.
  /// Files with this extension are
  /// encoded in BSON format.
  static const extension = '.sbn2';

  /// The old file extension used by the app.
  /// Files with this extension are
  /// encoded in JSON format.
  static const extensionOldJson = '.sbn';

  static const double gapBetweenPages = 16;

  /// Returns true if [path] belongs to a hidden file
  /// used by other functions of the app
  static bool isReservedPath(String path) {
    return _reservedFilePaths.any((regex) => regex.hasMatch(path));
  }

  static final _reservedFilePaths = <RegExp>[
    RegExp(RegExp.escape(Whiteboard.filePath)),
  ];

  /// Whether the platform can rasterize a pdf
  static var canRasterPdf = true;

  @override
  State<Editor> createState() => EditorState();
}

class EditorState extends State<Editor> with WidgetsBindingObserver {
  final log = Logger('EditorState');

  late var coreInfo = EditorCoreInfo.placeholder;

  final _canvasGestureDetectorKey = GlobalKey<CanvasGestureDetectorState>();
  final _transformationController = TransformationController();
  double get scrollY {
    final transformation = _transformationController.value;
    final scale = transformation.approxScale;
    final translation = transformation.getTranslation();
    final gestureDetector = _canvasGestureDetectorKey.currentState;

    if (gestureDetector == null) {
      log.warning('scrollY: Could not find CanvasGestureDetectorState');
      return translation.y / scale;
    } else {
      final middle = gestureDetector.containerBounds.maxHeight / 2;
      return (translation.y - middle) / scale + middle;
    }
  }

  double get scrollX {
    final transformation = _transformationController.value;
    final scale = transformation.approxScale;
    final translation = transformation.getTranslation();
    final gestureDetector = _canvasGestureDetectorKey.currentState;

    if (gestureDetector == null) {
      return translation.x / scale;
    } else {
      final middle = gestureDetector.containerBounds.maxWidth / 2;
      return (translation.x - middle) / scale + middle;
    }
  }

  /// Jump history stack for returning after clicking a bookmark/outline item.
  final _jumpBackStack = <_JumpLocation>[];
  Timer? _jumpBackHideTimer;
  var _showJumpBackPill = false;

  /// Dynamic velocity-scaled eraser tracking.
  DateTime? _lastEraserEventAt;
  double _smoothedEraserSpeed = 0;
  final _eraserCursor = ValueNotifier<EraserCursorState?>(null);
  final _shapePreview = ValueNotifier<ShapeScreenPreview?>(null);
  Offset? _shapeDragStartGlobal;
  Timer? _hoverIdleTimer;
  final _bodyStackKey = GlobalKey();

  /// Region screenshot capture overlay state + fast in-app clipboard slot.
  var _isCapturingRegion = false;
  Uint8List? _lastCapturedPng;
  Size? _lastCapturedLogicalSize;
  var _preferInAppCapture = false;
  ({Uint8List bytes, String extension, Size? preferredSize})? _pendingPaste;
  final _canvasRepaintKey = GlobalKey();

  var history = EditorHistory();

  late bool needsNaming = widget.needsNaming && stows.editorPromptRename.value;

  late Tool _currentTool = () {
    switch (stows.lastTool.value) {
      case .fountainPen:
        if (Pen.currentPen.toolId != stows.lastTool.value) {
          Pen.currentPen = Pen.fountainPen();
        }
        return Pen.currentPen;
      case .ballpointPen:
        if (Pen.currentPen.toolId != stows.lastTool.value) {
          Pen.currentPen = Pen.ballpointPen();
        }
        return Pen.currentPen;
      case .shapePen:
        if (Pen.currentPen.toolId != stows.lastTool.value) {
          Pen.currentPen = ShapePen();
        }
        return Pen.currentPen;
      case .highlighter:
        return Highlighter.currentHighlighter;
      case .pencil:
        return Pencil.currentPencil;
      case .eraser:
        return Eraser();
      case .select:
        return Select.currentSelect;
      case .textEditing:
        return Tool.textEditing;
      case .laserPointer:
        return LaserPointer.currentLaserPointer;
    }
  }();
  Tool get currentTool => _currentTool;
  set currentTool(Tool tool) {
    _currentTool = tool;
    if (tool is! Eraser) _lastNonEraserTool = tool;
    stows.lastTool.value = tool.toolId;
  }

  ValueNotifier<SavingState> savingState = ValueNotifier(SavingState.saved);
  Timer? _delayedSaveTimer;
  Timer? _watchServerTimer;

  // used to prevent accidentally drawing when pinch zooming
  var lastSeenPointerCount = 0;
  Timer? _lastSeenPointerCountTimer;

  ValueNotifier<QuillStruct?> quillFocus = ValueNotifier(null);

  /// The last non-Eraser [currentTool] value.
  late Tool _lastNonEraserTool = Pen.currentPen;

  /// If the stylus button is pressed, or was pressed, during the current draw gesture.
  ///
  /// For now, this also includes when an [PointerDeviceKind.inverseStylus] is
  /// used since the stylus rear-end and stylus button currently act the same.
  /// If we add customized button bindings, we may have to separate this again.
  var stylusButtonWasPressed = false;
  var _tempEraserActive = false;
  var _pendingTempEraserExit = false;
  Tool? _toolBeforeTempEraser;

  void _setTemporaryEraser(bool active) {
    if (active) {
      _pendingTempEraserExit = false;
      if (_tempEraserActive) return;
      if (_currentTool is Eraser) return;
      _toolBeforeTempEraser = _currentTool;
      _tempEraserActive = true;
      // Do NOT mutate stows.lastTool.value so force-closing mid-erase
      // never leaves the user stuck on Eraser next session.
      _currentTool = Eraser();
    } else {
      if (!_tempEraserActive) return;
      _tempEraserActive = false;
      _pendingTempEraserExit = false;
      _hoverIdleTimer?.cancel();
      _eraserCursor.value = null;
      final prev = _toolBeforeTempEraser ?? _lastNonEraserTool;
      _toolBeforeTempEraser = null;
      _currentTool = prev;
    }
  }

  static const _jsPluginChannel = MethodChannel(
    'com.adilhanney.saber/js_plugin',
  );

  @override
  void initState() {
    WidgetsBinding.instance.addObserver(this);
    DynamicMaterialApp.addFullscreenListener(_setState);
    if (Platform.isAndroid) {
      _jsPluginChannel.setMethodCallHandler(_handlePluginMethodCall);
    }
    PomodoroController.instance.onCompleted = _onPomodoroCompleted;

    _initAsync();
    _assignKeybindings();

    super.initState();
  }

  Future<dynamic> _handlePluginMethodCall(MethodCall call) async {
    if (call.method != 'pluginAction' || !mounted) return null;
    final args = (call.arguments as Map?)?.cast<String, dynamic>() ?? const {};
    final action = args['action'] as String?;

    if (action == 'insertImage') {
      final dataUrl = args['dataUrl'] as String? ?? '';
      final commaIdx = dataUrl.indexOf(',');
      final b64 = commaIdx != -1 ? dataUrl.substring(commaIdx + 1) : dataUrl;
      if (b64.isEmpty) return null;
      final bytes = base64Decode(b64);
      final w = (args['width'] as num?)?.toDouble() ?? 0;
      final h = (args['height'] as num?)?.toDouble() ?? 0;
      final target = _visibleCenterTarget();
      await _pickPhotos(
        [_PhotoInfo(bytes, '.png')],
        target.pageIndex,
        target.localCenter,
        (w > 10 && h > 10) ? Size(w, h) : null,
      );
      if (mounted) {
        ToastBubble.show(
          context,
          message: '插件已插入图片到第 ${target.pageIndex + 1} 页',
          icon: Icons.widgets_outlined,
        );
      }
    } else if (action == 'addBookmark') {
      _addPluginBookmark(args['label'] as String?);
    } else if (action == 'toast') {
      final message = args['message'] as String? ?? '';
      if (message.isNotEmpty) {
        ToastBubble.show(context, message: message, icon: Icons.info_outline);
      }
    }
    return null;
  }

  void _addPluginBookmark(String? rawLabel) {
    final label = rawLabel?.trim();
    final targetPage = _visibleCenterTarget().pageIndex;
    coreInfo.outline.add(
      NoteOutlineNode(
        id: NoteOutlineUtils.nextId('plugin'),
        title: (label != null && label.isNotEmpty) ? label : '插件书签',
        targetPageIndex: targetPage,
        source: NoteOutlineSource.user,
        colorValue: 0xFF2563EB,
      ),
    );
    setState(() {});
    autosaveAfterDelay();
    ToastBubble.show(
      context,
      message: '已添加书签到第 ${targetPage + 1} 页',
      icon: Icons.bookmark_add_outlined,
    );
  }

  void _onPomodoroCompleted() {
    if (!mounted) return;
    ToastBubble.show(
      context,
      message: '本轮专注完成！已自动记入专注记录',
      icon: Icons.emoji_events_outlined,
      duration: const Duration(milliseconds: 2800),
    );
  }

  void _openFloatingPomodoro() {
    PomodoroController.instance.setActiveNoteLabel(
      widget.customTitle ?? coreInfo.fileName,
    );
    PomodoroController.instance.open(expanded: true);
  }

  Future<void> _openPluginCenter() async {
    PomodoroController.instance.setActiveNoteLabel(
      widget.customTitle ?? coreInfo.fileName,
    );
    await showDialog<void>(
      context: context,
      builder: (_) => PluginCenterDialog(
        onOpenPomodoro: _openFloatingPomodoro,
        onRunPlugin: (SaberPlugin plugin) async {
          if (!Platform.isAndroid) {
            ToastBubble.show(context, message: '当前仅 Android 端支持 JS 插件');
            return;
          }
          await _jsPluginChannel.invokeMethod('openPluginDialog', {
            'title': plugin.name,
            'html': plugin.html,
          });
        },
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Noteshelf-style safety: flush pending changes immediately when switching
    // apps, locking the screen, or backgrounding the tablet.
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(saveToFile());
    } else if (state == AppLifecycleState.resumed) {
      // Returning from another app: check the real system clipboard first on
      // the next Paste tap in case the user copied an external image.
      _preferInAppCapture = false;
    }
  }

  void _initAsync() async {
    final filePath = await widget.initialPath;
    filenameTextEditingController.text = p.basename(filePath);

    if (needsNaming) {
      filenameTextEditingController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: filenameTextEditingController.text.length,
      );
    }

    await _loadCoreInfo(filePath);

    if (widget.pdfPath != null) {
      await importPdfFromFilePath(widget.pdfPath!);
    }
    if (widget.htmlPath != null) {
      await importHtmlFromFilePath(widget.htmlPath!);
    }
  }

  Future _loadCoreInfo(String filePath) async {
    coreInfo = await EditorCoreInfo.loadFromFilePath(filePath);
    if (coreInfo.readOnly) {
      log.info('Loaded file as read-only: ${coreInfo.readOnlyReason}');
    }

    for (int pageIndex = 0; pageIndex < coreInfo.pages.length; pageIndex++) {
      listenToQuillChanges(coreInfo.pages[pageIndex].quill, pageIndex);
    }

    if (coreInfo.isEmpty) {
      createPage(-1);
    } else {
      for (final page in coreInfo.pages) {
        page.backgroundImage?.onMoveImage = onMoveImage;
        page.backgroundImage?.onDeleteImage = onDeleteImage;
        page.backgroundImage?.onMiscChange = autosaveAfterDelay;
        for (final image in page.images) {
          image.onMoveImage = onMoveImage;
          image.onDeleteImage = onDeleteImage;
          image.onMiscChange = autosaveAfterDelay;
        }
      }
    }

    if (currentTool == Tool.textEditing) {
      int pageIndex;
      if (coreInfo.initialPageIndex != null) {
        pageIndex = coreInfo.initialPageIndex!;
      } else {
        pageIndex = 0;
      }
      assert(pageIndex < coreInfo.pages.length);

      quillFocus.value = coreInfo.pages[pageIndex].quill
        ..focusNode.requestFocus();
    }

    if (coreInfo.filePath == Whiteboard.filePath &&
        stows.autoClearWhiteboardOnExit.value &&
        Whiteboard.needsToAutoClearWhiteboard) {
      // clear whiteboard (and add to history)
      clearAllPages();

      // save cleared whiteboard
      await saveToFile();
      Whiteboard.needsToAutoClearWhiteboard = false;
    } else {
      setState(() {});
    }

    // Backfill PDF outlines lazily for notes imported before EXP-02.
    if (!NoteOutlineUtils.hasPdfOutline(coreInfo.outline) && _hasPdfPages) {
      unawaited(_backfillPdfOutlines(silent: true));
    }
  }

  bool get _hasPdfPages => coreInfo.pages.any(
    (page) =>
        page.backgroundImage is PdfEditorImage ||
        page.images.any((img) => img is PdfEditorImage),
  );

  Future<int> _backfillPdfOutlines({bool silent = false}) async {
    final groups = <String, ({PdfEditorImage image, int minPageIndex, int maxPdfPage})>{};
    for (int i = 0; i < coreInfo.pages.length; i++) {
      final bg = coreInfo.pages[i].backgroundImage;
      if (bg is! PdfEditorImage) continue;
      final key = bg.pdfFile?.path ?? 'inline_pdf_${bg.id}.pdf';
      final existing = groups[key];
      if (existing == null) {
        groups[key] = (image: bg, minPageIndex: i, maxPdfPage: bg.pdfPage);
      } else if (bg.pdfPage > existing.maxPdfPage) {
        groups[key] = (
          image: existing.image,
          minPageIndex: existing.minPageIndex,
          maxPdfPage: bg.pdfPage,
        );
      }
    }
    if (groups.isEmpty) return 0;

    final existingKeys = NoteOutlineUtils.pdfSourceKeys(coreInfo.outline);
    var addedTotal = 0;
    final multiple =
        groups.length > 1 || NoteOutlineUtils.hasPdfOutline(coreInfo.outline);

    for (final entry in groups.entries) {
      if (existingKeys.contains(entry.key) && silent) continue;
      try {
        final pdfDoc = await coreInfo.assetCache.pdfDocumentCache.load(
          entry.key,
          pdfBytes: entry.value.image.pdfBytes,
        );
        final pdfNodes = await pdfDoc.loadOutline();
        if (pdfNodes.isEmpty) continue;
        final sourceName = entry.value.image.pdfFile != null
            ? p.basename(entry.value.image.pdfFile!.path)
            : 'PDF';
        final converted = NoteOutlineUtils.fromPdfOutline(
          pdfNodes,
          pageOffset: entry.value.minPageIndex,
          pdfPageCount: pdfDoc.pages.length,
          totalPageCount: coreInfo.pages.length,
          pdfSourceKey: entry.key,
          wrapInGroupTitle: multiple ? sourceName : null,
        );
        coreInfo.outline.addAll(converted);
        addedTotal += _countOutlineNodes(converted);
      } catch (e, st) {
        log.warning('Failed to backfill PDF outline for ${entry.key}: $e', e, st);
      }
    }

    if (addedTotal > 0 && mounted) {
      setState(() {});
      autosaveAfterDelay();
    }
    return addedTotal;
  }

  int _countOutlineNodes(List<NoteOutlineNode> nodes) {
    int count = 0;
    for (final n in nodes) {
      count += 1 + _countOutlineNodes(n.children);
    }
    return count;
  }

  void _setState() => setState(() {});

  Keybinding? _ctrlZ, _ctrlY, _ctrlShiftZ;
  void _assignKeybindings() {
    _ctrlZ = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyZ),
    ], inclusive: true);
    _ctrlY = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyY),
    ], inclusive: true);
    _ctrlShiftZ = Keybinding([
      KeyCode.ctrl,
      KeyCode.shift,
      KeyCode.from(LogicalKeyboardKey.keyZ),
    ], inclusive: true);
    Keybinder.bind(_ctrlZ!, undo);
    Keybinder.bind(_ctrlY!, redo);
    Keybinder.bind(_ctrlShiftZ!, redo);
  }

  void _removeKeybindings() {
    if (_ctrlZ != null) Keybinder.remove(_ctrlZ!);
    if (_ctrlY != null) Keybinder.remove(_ctrlY!);
    if (_ctrlShiftZ != null) Keybinder.remove(_ctrlShiftZ!);
  }

  /// Creates pages until the given page index exists,
  /// plus an extra blank page
  void createPage(int pageIndex) {
    while (pageIndex >= coreInfo.pages.length - 1) {
      final page = EditorPage();
      coreInfo.pages.add(page);
      listenToQuillChanges(page.quill, coreInfo.pages.length - 1);
    }
  }

  void removeExcessPages() {
    bool removedAPage = false;

    // remove excess pages if all pages >= this one are empty
    for (int i = coreInfo.pages.length - 1; i >= 1; --i) {
      final thisPage = coreInfo.pages[i];
      final prevPage = coreInfo.pages[i - 1];
      if (thisPage.isEmpty && prevPage.isEmpty) {
        final page = coreInfo.pages.removeAt(i);
        page.dispose();
        removedAPage = true;
      } else {
        break;
      }
    }

    if (removedAPage) {
      // scroll to the last page (only if we're below the last page)

      final scrollY = this.scrollY;
      final size = MediaQuery.sizeOf(context);
      final axis = stows.editorScrollAxis.value;
      late final topOfLastPage = -CanvasGestureDetector.getTopOfPage(
        pageIndex: coreInfo.pages.length - 1,
        pages: coreInfo.pages,
        screenWidth: size.width,
        screenHeight: size.height,
        axis: axis,
      );
      final bottomOfLastPage = -CanvasGestureDetector.getTopOfPage(
        pageIndex: coreInfo.pages.length,
        pages: coreInfo.pages,
        screenWidth: size.width,
        screenHeight: size.height,
        axis: axis,
      );

      final scrollOffset = axis == Axis.vertical ? scrollY : scrollX;
      if (scrollOffset < bottomOfLastPage) {
        _transformationController.value = axis == Axis.vertical
            ? Matrix4.translationValues(0, topOfLastPage + 50, 0)
            : Matrix4.translationValues(topOfLastPage + 50, 0, 0);
      }
    }
  }

  void undo([Historic? historic]) {
    if (historic == null) {
      if (!history.canUndo) return;

      // if we disabled redo, re-enable it
      if (!history.canRedo) {
        // no redo is possible, so clear the redo stack
        history.clearRedo();
        // don't disable redoing anymore
        history.canRedo = true;
      }

      historic = history.undo();
    }

    switch (historic) {
      case (final HistoricAdd historic):
        for (final stroke in historic.strokes) {
          coreInfo.pages[stroke.pageIndex].strokes.remove(stroke);
        }
        for (final image in historic.images) {
          coreInfo.pages[image.pageIndex].images.remove(image);
        }
        removeExcessPages();

      case (final HistoricDelete historic):
        for (final stroke in historic.strokes) {
          createPage(stroke.pageIndex);
          coreInfo.pages[stroke.pageIndex].insertStroke(stroke);
        }
        for (final image in historic.images) {
          createPage(image.pageIndex);
          coreInfo.pages[image.pageIndex].images.add(image);
          image.newImage = true;
        }

      case (final HistoricStrokeReplace historic):
        final page = coreInfo.pages[historic.pageIndex];
        for (final stroke in historic.added) {
          page.strokes.remove(stroke);
        }
        for (final stroke in historic.removed) {
          page.insertStroke(stroke);
        }
        page.redrawStrokes();

      case (final HistoricPageDelete historic):
        // make sure we already have a (blank/otherwise) page at this index
        createPage(historic.pageIndex - 1);

        // insert the page at the correct index
        coreInfo.pages.insert(historic.pageIndex, historic.page);

        // fix the page indices of all following pages
        for (int i = historic.pageIndex + 1; i < coreInfo.pages.length; ++i) {
          final page = coreInfo.pages[i];
          page.updatePageIndex(i);
        }
        NoteOutlineUtils.remapOnInsert(
          coreInfo.outline,
          insertIndex: historic.pageIndex,
          count: 1,
        );

      case (final HistoricMultiplePageDelete historic):
        // make sure we already have a (blank/otherwise) page at this index
        createPage(historic.pageIndex - 1);

        // insert the pages at the correct index
        coreInfo.pages.insertAll(historic.pageIndex, historic.pages);

        // fix the page indices of all following pages
        for (
          var i = historic.pageIndex + historic.pages.length;
          i < coreInfo.pages.length;
          ++i
        ) {
          final page = coreInfo.pages[i];
          page.updatePageIndex(i);
        }
        NoteOutlineUtils.remapOnInsert(
          coreInfo.outline,
          insertIndex: historic.pageIndex,
          count: historic.pages.length,
        );

      case (final HistoricPageInsert historic):
        // remove the page at the given index
        coreInfo.pages.removeAt(historic.pageIndex);

        // fix the page indices of all following pages
        for (int i = historic.pageIndex; i < coreInfo.pages.length; ++i) {
          final page = coreInfo.pages[i];
          page.updatePageIndex(i);
        }
        NoteOutlineUtils.remapOnDelete(
          coreInfo.outline,
          deleteIndex: historic.pageIndex,
          count: 1,
        );

      case (final HistoricMultiplePageInsert historic):
        // remove the page at the given index
        coreInfo.pages.removeRange(
          historic.pageIndex,
          historic.pageIndex + historic.pages.length,
        );

        // fix the page indices of all following pages
        for (var i = historic.pageIndex; i < coreInfo.pages.length; ++i) {
          final page = coreInfo.pages[i];
          page.updatePageIndex(i);
        }
        NoteOutlineUtils.remapOnDelete(
          coreInfo.outline,
          deleteIndex: historic.pageIndex,
          count: historic.pages.length,
        );

      case (final HistoricMove historic):
        for (final stroke in historic.strokes) {
          stroke.shift(Offset(-historic.offset.left, -historic.offset.top));
          if (historic.pageIndex != historic.prevPageIndex) {
            moveStrokeToPage(
              stroke,
              historic.pageIndex,
              historic.prevPageIndex,
            );
          }
        }
        final select = Select.currentSelect;
        if (select.doneSelecting) {
          select.selectResult.path = select.selectResult.path.shift(
            Offset(-historic.offset.left, -historic.offset.top),
          );
          if (historic.pageIndex != historic.prevPageIndex) {
            select.selectResult.pageIndexStart = historic.prevPageIndex;
            select.selectResult.pageIndex = historic.prevPageIndex;
          }
        }
        for (final image in historic.images) {
          image.dstRect = .fromLTRB(
            image.dstRect.left - historic.offset.left,
            image.dstRect.top - historic.offset.top,
            image.dstRect.right - historic.offset.right,
            image.dstRect.bottom - historic.offset.bottom,
          );
          if (historic.pageIndex != historic.prevPageIndex) {
            moveImageToPage(image, historic.pageIndex, historic.prevPageIndex);
          }
        }

      case (final HistoricQuillChange historic):
        final quill = coreInfo.pages[historic.pageIndex].quill;
        quill.controller.undo();

      case (final HistoricQuillReverseChange historic):
        final quill = coreInfo.pages[historic.pageIndex].quill;
        quill.controller.redo();

      case (final HistoricColorChange historic):
        for (final entry in historic.colorChanges.entries) {
          entry.key.color = entry.value.previous;
        }

      case (final HistoricBackgroundPatternChange historic):
        coreInfo.backgroundPattern = historic.change.previous;
    }

    if (historic is! HistoricMove) {
      Select.currentSelect.unselect();
    }

    if (mounted) setState(() {});

    autosaveAfterDelay();
  }

  void redo() {
    if (!history.canRedo) return;
    final historic = history.redo();
    undo(historic.reverse());
  }

  int? onWhichPageIsFocalPoint(Offset focalPoint) {
    for (int i = 0; i < coreInfo.pages.length; ++i) {
      final renderBox = coreInfo.pages[i].renderBox;
      if (renderBox == null) continue;

      final pageBounds = Offset.zero & coreInfo.pages[i].size;
      if (pageBounds.contains(renderBox.globalToLocal(focalPoint))) {
        return i;
      }
    }
    return null;
  }

  /// The position of the previous draw gesture event.
  /// Used to move a selection.
  Offset previousPosition = .zero;

  /// The total offset of the current move gesture.
  /// Used to record a move in the history.
  Offset moveOffset = .zero;

  var isHovering = true;
  int? dragPageIndex;
  PointerDeviceKind? currentPointerKind;
  double? currentPressure;
  bool isDrawGesture(ScaleStartDetails details) {
    if (coreInfo.readOnly) return false;
    if (_pendingPaste != null) return false;

    CanvasImage.activeListener
        .notifyListenersPlease(); // un-select active image

    _lastSeenPointerCountTimer?.cancel();
    if (lastSeenPointerCount >= 2) {
      // was a zoom gesture, ignore
      lastSeenPointerCount = lastSeenPointerCount;
      return false;
    } else if (details.pointerCount >= 2) {
      // is a zoom gesture, remove accidental stroke
      if (lastSeenPointerCount == 1 &&
          stows.editorFingerDrawing.value &&
          (currentTool is Pen || currentTool is Eraser)) {
        final item = history.removeAccidentalStroke();
        if (item != null) undo(item);
      }
      lastSeenPointerCount = details.pointerCount;
      return false;
    } else {
      // is a stroke
      lastSeenPointerCount = details.pointerCount;
    }

    if (currentTool == Tool.textEditing) return false;

    if (!stows.editorFingerDrawing.value &&
        currentPointerKind != .stylus &&
        currentPointerKind != .invertedStylus &&
        currentPressure == null) {
      log.fine('Non-stylus found, rejected stroke');
      return false;
    }

    dragPageIndex = onWhichPageIsFocalPoint(details.focalPoint);
    return dragPageIndex != null;
  }

  static const changePageThreshold = 50.0;

  void onDrawStart(ScaleStartDetails details) {
    final page = coreInfo.pages[dragPageIndex!];
    final position = page.renderBox!.globalToLocal(details.focalPoint);
    history.canRedo = false;

    if (currentTool is Pen) {
      (currentTool as Pen).onDragStart(
        position,
        page,
        dragPageIndex!,
        currentPressure,
      );
      if (currentTool is ShapePen &&
          (ShapePen.activeCustomTemplate != null ||
              ShapePen.activePreset != PresetShape.freeform)) {
        final stackBox =
            _bodyStackKey.currentContext?.findRenderObject() as RenderBox?;
        final localStart = stackBox?.globalToLocal(details.focalPoint);
        _shapeDragStartGlobal = details.focalPoint;
        if (localStart != null) {
          final sp = currentTool as ShapePen;
          _shapePreview.value = ShapeScreenPreview(
            preset: ShapePen.activePreset,
            customTemplate: ShapePen.activeCustomTemplate,
            start: localStart,
            end: localStart,
            color: sp.color,
            strokeWidth:
                sp.options.size * _transformationController.value.approxScale,
          );
        }
      }
    } else if (currentTool is Eraser) {
      _lastEraserEventAt = DateTime.now();
      _smoothedEraserSpeed = 0;
      final eraser = currentTool as Eraser;
      _updateEraserCursor(details.focalPoint, eraser.size);
      if (stows.eraserPartialMode.value) {
        final res = eraser.splitStrokesPartially(position, page.strokes);
        if (res.removed.isNotEmpty) {
          for (final s in res.removed) {
            page.strokes.remove(s);
          }
          page.strokes.addAll(res.added);
          page.redrawStrokes();
        }
      } else {
        for (final stroke in eraser.checkForOverlappingStrokes(
          position,
          page.strokes,
        )) {
          page.strokes.remove(stroke);
        }
      }
      removeExcessPages();
    } else if (currentTool is Select) {
      final select = currentTool as Select;
      if (select.doneSelecting &&
          select.selectResult.pageIndex == dragPageIndex! &&
          select.selectResult.path.contains(position)) {
        // drag selection in onDrawUpdate
      } else {
        select.onDragStart(position, dragPageIndex!);
        history.canRedo = true; // selection doesn't affect history
      }
    } else if (currentTool is LaserPointer) {
      (currentTool as LaserPointer).onDragStart(position, page, dragPageIndex!);
    }

    previousPosition = position;
    moveOffset = .zero;

    if (currentTool is! Select) {
      Select.currentSelect.unselect();
    }

    // setState to let canvas know about currentStroke
    setState(() {});
  }

  void onDrawUpdate(ScaleUpdateDetails details) {
    if (dragPageIndex == null) {
      return;
    }
    final page = coreInfo.pages[dragPageIndex!];
    Offset position = page.renderBox!.globalToLocal(details.focalPoint);
    Offset offset = position - previousPosition;

    if (currentTool is Pen) {
      (currentTool as Pen).onDragUpdate(position, currentPressure);
      if (currentTool is ShapePen &&
          (ShapePen.activeCustomTemplate != null ||
              ShapePen.activePreset != PresetShape.freeform)) {
        final stackBox =
            _bodyStackKey.currentContext?.findRenderObject() as RenderBox?;
        final gStart = _shapeDragStartGlobal;
        if (stackBox != null && gStart != null) {
          final sp = currentTool as ShapePen;
          _shapePreview.value = ShapeScreenPreview(
            preset: ShapePen.activePreset,
            customTemplate: ShapePen.activeCustomTemplate,
            start: stackBox.globalToLocal(gStart),
            end: stackBox.globalToLocal(details.focalPoint),
            color: sp.color,
            strokeWidth:
                sp.options.size * _transformationController.value.approxScale,
          );
        }
      } else {
        page.redrawStrokes();
      }
    } else if (currentTool is Eraser) {
      final eraser = currentTool as Eraser;
      final now = DateTime.now();
      final lastAt = _lastEraserEventAt;
      _lastEraserEventAt = now;
      if (lastAt != null) {
        final dtSec = now.difference(lastAt).inMicroseconds / 1e6;
        if (dtSec > 0.001 && dtSec < 0.5) {
          final instantSpeed = offset.distance / dtSec;
          _smoothedEraserSpeed = _smoothedEraserSpeed * 0.6 + instantSpeed * 0.4;
        }
      }
      final dynamicSize = computeDynamicEraserSize(
        baseSize: eraser.size,
        speedPxPerSec: _smoothedEraserSpeed,
        enabled: stows.eraserSpeedScaling.value,
      );
      _updateEraserCursor(details.focalPoint, dynamicSize);
      bool changedAny = false;
      if (stows.eraserPartialMode.value) {
        final res = eraser.splitStrokesPartially(
          position,
          page.strokes,
          overrideSize: dynamicSize,
        );
        if (res.removed.isNotEmpty) {
          for (final s in res.removed) {
            page.strokes.remove(s);
          }
          page.strokes.addAll(res.added);
          changedAny = true;
        }
      } else {
        final hits = eraser.checkForOverlappingStrokes(
          position,
          page.strokes,
          overrideSize: dynamicSize,
        );
        if (hits.isNotEmpty) {
          for (final stroke in hits) {
            page.strokes.remove(stroke);
          }
          changedAny = true;
        }
      }
      if (changedAny) {
        page.redrawStrokes();
        removeExcessPages();
      }
    } else if (currentTool is Select) {
      final select = currentTool as Select;
      if (select.doneSelecting) {
        // Between -1 and 1
        int pageOffset = 0;
        if (position.dy > page.size.height + changePageThreshold) {
          // Selection is dragged past the bottom of the original page
          if (coreInfo.pages.length > select.selectResult.pageIndex + 1) {
            offset = Offset(
              offset.dx,
              offset.dy - (page.size.height + changePageThreshold),
            );
            pageOffset = 1;
          }
        } else if (position.dy < -changePageThreshold) {
          // Selection is dragged past the top of the original page
          if (select.selectResult.pageIndex > 0) {
            offset = Offset(
              offset.dx,
              offset.dy + (page.size.height + changePageThreshold),
            );
            pageOffset = -1;
          }
        }
        for (final stroke in select.selectResult.strokes) {
          stroke.shift(offset);
        }
        for (final image in select.selectResult.images) {
          image.dstRect = image.dstRect.shift(offset);
        }
        select.selectResult.path = select.selectResult.path.shift(offset);

        if (pageOffset != 0) {
          offset = position - previousPosition;
          selectionOffsetPage(select, pageOffset);
          dragPageIndex = onWhichPageIsFocalPoint(details.focalPoint);

          if (dragPageIndex == null) {
            return;
          }
          final pageNew = coreInfo.pages[dragPageIndex!];
          // Recalculate position according new drag page
          position = pageNew.renderBox!.globalToLocal(details.focalPoint);
          // Recalculate the offset as if the selection were always moving to one page. Important for undo/redo
          offset = Offset(
            offset.dx,
            offset.dy - pageOffset * (page.size.height + changePageThreshold),
          );
          pageNew.redrawStrokes();
        }
      } else {
        select.onDragUpdate(position);
      }
      page.redrawStrokes();
    } else if (currentTool is LaserPointer) {
      (currentTool as LaserPointer).onDragUpdate(position);
      page.redrawStrokes();
    }
    previousPosition = position;
    moveOffset += offset;
  }

  bool moveStrokeToPage(Stroke stroke, int pageIndexOrig, int pageIndexDest) {
    if (pageIndexOrig == pageIndexDest ||
        pageIndexOrig == -1 ||
        pageIndexDest == -1) {
      return false;
    }
    if (pageIndexOrig < 0 || pageIndexOrig > coreInfo.pages.length - 1) {
      return false;
    }
    if (pageIndexDest < 0 || pageIndexDest > coreInfo.pages.length - 1) {
      return false;
    }
    final pageOrig = coreInfo.pages[pageIndexOrig];
    final pageDest = coreInfo.pages[pageIndexDest];

    pageOrig.strokes.remove(stroke);
    stroke.pageIndex = pageIndexDest;
    stroke.page = pageDest;
    pageDest.insertStroke(stroke);
    return true;
  }

  bool moveImageToPage(
    EditorImage image,
    int pageIndexOrig,
    int pageIndexDest,
  ) {
    if (pageIndexOrig == pageIndexDest ||
        pageIndexOrig == -1 ||
        pageIndexDest == -1) {
      return false;
    }
    if (pageIndexOrig < 0 || pageIndexOrig > coreInfo.pages.length - 1) {
      return false;
    }
    if (pageIndexDest < 0 || pageIndexDest > coreInfo.pages.length - 1) {
      return false;
    }
    final pageOrig = coreInfo.pages[pageIndexOrig];
    final pageDest = coreInfo.pages[pageIndexDest];

    pageOrig.images.remove(image);
    image.pageIndex = pageIndexDest;
    pageDest.images.add(image);
    return true;
  }

  void selectionOffsetPage(Select select, int pageOffset) {
    final int oldPage = select.selectResult.pageIndex;
    final int newPage = select.selectResult.pageIndex + pageOffset;
    if (oldPage < 0 || oldPage > coreInfo.pages.length - 1) {
      return;
    }
    if (newPage < 0 || newPage > coreInfo.pages.length - 1) {
      return;
    }
    final strokes = select.selectResult.strokes;
    final images = select.selectResult.images;

    setState(() {
      for (final stroke in strokes) {
        moveStrokeToPage(stroke, oldPage, newPage);
      }
      for (final image in images) {
        moveImageToPage(image, oldPage, newPage);
      }
      select.selectResult.pageIndex += pageOffset;
    });
  }

  void onDrawEnd(ScaleEndDetails details) {
    if (dragPageIndex == null) {
      return;
    }
    final page = coreInfo.pages[dragPageIndex!];
    bool shouldSave = true;
    setState(() {
      if (currentTool is Pen) {
        _shapePreview.value = null;
        _shapeDragStartGlobal = null;
        final newStroke = (currentTool as Pen).onDragEnd();
        if (newStroke == null) return;
        if (newStroke.isEmpty) return;

        if (stows.autoStraightenLines.value &&
            currentTool is! ShapePen &&
            newStroke.isStraightLine()) {
          newStroke.convertToLine();
        }

        createPage(newStroke.pageIndex);
        final allNew = <Stroke>[
          newStroke,
          if (currentTool is ShapePen) ...ShapePen.pendingExtraStrokes,
        ];
        if (currentTool is ShapePen) {
          ShapePen.pendingExtraStrokes.clear();
          final label = ShapePen.lastRecognizedLabel;
          ShapePen.lastRecognizedLabel = null;
          if (label != null && mounted) {
            ToastBubble.show(
              context,
              message: '已识别：$label',
              icon: Icons.auto_awesome,
              duration: const Duration(milliseconds: 1100),
            );
          }
        }
        for (final s in allNew) {
          page.insertStroke(s);
        }
        history.recordChange(HistoricAdd(strokes: allNew, images: []));
      } else if (currentTool is Eraser) {
        _lastEraserEventAt = null;
        _smoothedEraserSpeed = 0;
        _eraserCursor.value = null;
        final eraser = currentTool as Eraser;
        final partial = eraser.onPartialDragEnd();
        final erased = eraser.onDragEnd();
        final erasePageIndex = dragPageIndex!;
        if (_pendingTempEraserExit) {
          // Button was released mid-stroke; now that undo history is ready,
          // restore the user's previous writing tool cleanly.
          stylusButtonWasPressed = false;
          _setTemporaryEraser(false);
        } else if (!_tempEraserActive && stows.disableEraserAfterUse.value) {
          // Only auto-revert if this was a normal toolbar eraser stroke.
          stylusButtonWasPressed = false;
          currentTool = _lastNonEraserTool;
        }
        dragPageIndex = null;
        if (partial.removed.isNotEmpty || partial.added.isNotEmpty) {
          history.recordChange(
            HistoricStrokeReplace(
              pageIndex: erasePageIndex,
              removed: partial.removed,
              added: partial.added,
            ),
          );
        } else if (erased.isNotEmpty) {
          history.recordChange(HistoricDelete(strokes: erased, images: []));
        } else {
          return;
        }
      } else if (currentTool is Select) {
        if (moveOffset == .zero) return;
        final select = currentTool as Select;
        if (select.doneSelecting) {
          history.recordChange(
            HistoricMove(
              pageIndex: select.selectResult.pageIndex,
              prevPageIndex: select.selectResult.pageIndexStart!,
              strokes: select.selectResult.strokes,
              images: select.selectResult.images,
              offset: .fromLTRB(
                moveOffset.dx,
                moveOffset.dy,
                moveOffset.dx,
                moveOffset.dy,
              ),
            ),
          );
          select.selectResult.pageIndexStart = select.selectResult.pageIndex;
        } else {
          shouldSave = false;
          select.onDragEnd(page.strokes, page.images);

          if (select.selectResult.isEmpty) {
            Select.currentSelect.unselect();
          }
        }
      } else if (currentTool is LaserPointer) {
        shouldSave = false;
        final newStroke = (currentTool as LaserPointer).onDragEnd(
          page.redrawStrokes,
          (Stroke stroke) {
            page.laserStrokes.remove(stroke);
          },
        );
        if (newStroke != null) page.laserStrokes.add(newStroke);
      }
    });

    if (shouldSave) autosaveAfterDelay();
  }

  void onInteractionEnd(ScaleEndDetails details) {
    // reset after 1ms to keep track of the same gesture only
    _lastSeenPointerCountTimer?.cancel();
    _lastSeenPointerCountTimer = Timer(const Duration(milliseconds: 10), () {
      lastSeenPointerCount = 0;
    });
  }

  void updatePointerData(PointerDeviceKind kind, double? pressure) {
    currentPointerKind = kind;
    currentPressure = pressure;
  }

  void onHovering() {
    isHovering = true;
  }

  void onHoveringEnd() {
    isHovering = false;
    _hoverIdleTimer?.cancel();
    _eraserCursor.value = null;
  }

  void _updateEraserCursor(Offset globalPos, double pageRadius) {
    final stackBox = _bodyStackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || !stackBox.hasSize) return;
    final scale = _transformationController.value.approxScale;
    _eraserCursor.value = EraserCursorState(
      localPosition: stackBox.globalToLocal(globalPos),
      radius: pageRadius * scale,
    );
  }

  void _handleHoverPosition(Offset globalPos) {
    if (currentTool is Eraser) {
      _updateEraserCursor(globalPos, (currentTool as Eraser).size);
      // Safety net in case Samsung firmware skips ACTION_HOVER_EXIT when lifting
      // the S Pen quickly out of hover proximity.
      _hoverIdleTimer?.cancel();
      _hoverIdleTimer = Timer(const Duration(milliseconds: 900), () {
        if (mounted && dragPageIndex == null) {
          _eraserCursor.value = null;
        }
      });
    } else if (_eraserCursor.value != null) {
      _hoverIdleTimer?.cancel();
      _eraserCursor.value = null;
    }
  }

  Future<void> _handleQuickTap(Offset globalPos, PointerDeviceKind kind) async {
    // 1) Tap-to-place mode for pasted screenshots / images.
    final pending = _pendingPaste;
    if (pending != null) {
      final targetPage = onWhichPageIsFocalPoint(globalPos);
      if (targetPage == null) return;
      final page = coreInfo.pages[targetPage];
      final renderBox = page.renderBox;
      if (renderBox == null) return;
      final localCenter = renderBox.globalToLocal(globalPos);
      setState(() => _pendingPaste = null);
      await _pickPhotos(
        [_PhotoInfo(pending.bytes, pending.extension)],
        targetPage,
        localCenter,
        pending.preferredSize,
      );
      if (mounted) {
        ToastBubble.show(
          context,
          message: '已贴入第 ${targetPage + 1} 页',
          icon: Icons.check_circle_outline,
        );
      }
      return;
    }

    if (currentTool is Eraser && !coreInfo.readOnly) return;

    final pageIndex = onWhichPageIsFocalPoint(globalPos);
    if (pageIndex == null) return;
    final page = coreInfo.pages[pageIndex];
    final bg = page.backgroundImage;
    final renderBox = page.renderBox;
    if (bg is! PdfEditorImage || renderBox == null) return;

    final linkCount = await bg.ensureLinksLoaded();
    if (!mounted) return;
    final localPos = renderBox.globalToLocal(globalPos);
    final hit = bg.hitTestLink(localPos, page.size);
    final destPage = hit?.targetPageNumber;
    debugPrint(
      'PDFLINK_DEBUG tap kind=${kind.name} page=$pageIndex pdfPage=${bg.pdfPage} '
      'local=(${localPos.dx.toStringAsFixed(1)},${localPos.dy.toStringAsFixed(1)}) '
      'pageSize=(${page.size.width.toStringAsFixed(1)},${page.size.height.toStringAsFixed(1)}) '
      'links=$linkCount hitPage=$destPage hitY=${hit?.targetYRatio?.toStringAsFixed(3)}',
    );
    if (destPage == null || destPage < 1) return;

    // If an S Pen quick-tap created a tiny accidental 1-stroke dot on top of
    // the PDF link, remove that accidental dot before jumping.
    if (kind == .stylus && history.canUndo && !coreInfo.readOnly) {
      final last = history.peekUndo();
      if (last is HistoricAdd && last.images.isEmpty && last.strokes.length == 1) {
        final s = last.strokes.single;
        if (s.pageIndex == pageIndex && s.length <= 4) {
          undo(history.removeAccidentalStroke());
        }
      }
    }

    _handlePdfLinkJump(
      PdfLinkJumpNotification(
        targetPdfPageNumber: destPage,
        pdfSourceKey: bg.pdfFile?.path ?? 'inline_pdf_${bg.id}.pdf',
        sourcePageIndex: pageIndex,
        targetYRatio: hit?.targetYRatio,
      ),
    );
  }

  void onStylusButtonChanged(bool buttonIsPressed) {
    final mode = stows.spenButtonMode.value;
    if (mode == SpenButtonMode.disabled) return;

    if (mode == SpenButtonMode.toggleEraser) {
      if (buttonIsPressed) {
        stylusButtonWasPressed = true;
        _setTemporaryEraser(!_tempEraserActive);
        if (mounted) setState(() {});
      }
      return;
    }

    // holdEraser (Noteshelf-style): hold side button to erase across multiple
    // strokes; release to restore previous tool immediately (or right after
    // the active erase stroke finishes so undo history stays intact).
    stylusButtonWasPressed = buttonIsPressed;
    if (buttonIsPressed) {
      _setTemporaryEraser(true);
    } else {
      if (dragPageIndex != null && _tempEraserActive) {
        _pendingTempEraserExit = true;
      } else {
        _setTemporaryEraser(false);
      }
    }

    if (mounted) setState(() {});
  }

  void onMoveImage(EditorImage image, Rect offset) {
    history.recordChange(
      HistoricMove(
        pageIndex: image.pageIndex,
        prevPageIndex: image.pageIndex,
        strokes: [],
        images: [image],
        offset: offset,
      ),
    );
    // setState to update undo button
    setState(() {});
    autosaveAfterDelay();
  }

  void onDeleteImage(EditorImage image) {
    history.recordChange(HistoricDelete(strokes: [], images: [image]));
    setState(() {
      coreInfo.pages[image.pageIndex].images.remove(image);
    });
    autosaveAfterDelay();
  }

  void listenToQuillChanges(QuillStruct quill, int pageIndex) {
    quill.changeSubscription?.cancel();
    quill.changeSubscription = quill.controller.changes.listen((event) {
      final undoRedoButtonsNeedUpdating = !history.canUndo || history.canRedo;
      _addQuillChangeToHistory(
        quill: quill,
        pageIndex: pageIndex,
        event: event,
      );
      createPage(pageIndex); // create empty last page
      if (undoRedoButtonsNeedUpdating) {
        setState(() {});
      }
      autosaveAfterDelay();
    });
    quill.focusNode.addListener(_onQuillFocusChange);
  }

  void _onQuillFocusChange() {
    for (final page in coreInfo.pages) {
      if (!page.quill.focusNode.hasFocus) continue;
      quillFocus.value = page.quill;
    }
  }

  void _addQuillChangeToHistory({
    required QuillStruct quill,
    required int pageIndex,
    required flutter_quill.DocChange event,
  }) {
    final eventWasUndo = quill.controller.hasRedo;
    if (eventWasUndo) return;

    // the change subscription sometimes fires multiple times for the same change
    // so compare the "before" of each change to merge them
    if (history.canUndo && !history.canRedo) {
      final lastChange = history.peekUndo();
      if (lastChange is HistoricQuillChange &&
          lastChange.pageIndex == pageIndex &&
          lastChange.quillChange.before == event.before) {
        // Remove the last change, to be replaced.
        // This only pops it from the list; [this.undo] is not called.
        history.undo();
      }
    }

    history.recordChange(
      HistoricQuillChange(pageIndex: pageIndex, quillChange: event),
    );
  }

  void _refreshCurrentNote() async {
    if (coreInfo.readOnlyReason != .watchingServer) return;
    if (!stows.loggedIn) return;

    final relativeFilePath = coreInfo.filePath;
    assert(relativeFilePath.isNotEmpty, 'Cannot refresh unnamed file');
    final syncFile = await SaberSyncFile.relative(
      relativeFilePath + Editor.extension,
    );

    final bestFile = await SaberSyncInterface.getBestFile(
      syncFile,
      onLocalFileNotFound: .local,
      onEqualFiles: .local,
      preferCache: false,
    );
    if (bestFile != .remote) return;

    late final StreamSubscription<SaberSyncFile> subscription;
    void listener(SaberSyncFile transferred) {
      if (transferred != syncFile) return;
      subscription.cancel();
      _loadCoreInfo(relativeFilePath)
          .then((_) => coreInfo.readOnlyReason = .watchingServer);
    }

    subscription = syncer.downloader.transferStream.listen(listener);

    await syncer.downloader.enqueue(syncFile: syncFile);
    syncer.downloader.bringToFront(syncFile);
  }

  void autosaveAfterDelay() {
    if (history.isCurrentStateSaved) return cancelAutosaveAndMarkSaved();

    late final void Function() callback;

    void startTimer() {
      _delayedSaveTimer?.cancel();
      if (stows.autosaveDelay.value < 0) return;
      _delayedSaveTimer = Timer(
        Duration(milliseconds: stows.autosaveDelay.value),
        callback,
      );
    }

    callback = () {
      if (Pen.currentStroke != null) {
        // don't save yet if the pen is currently drawing
        startTimer();
        return;
      }
      saveToFile();
    };

    savingState.value = .waitingToSave;
    startTimer();
  }

  void cancelAutosaveAndMarkSaved() {
    _delayedSaveTimer?.cancel();
    savingState.value = .saved;
    history.markLastChangeAsSaved();
  }

  Future<void> saveToFile() async {
    if (coreInfo.readOnly) return;

    switch (savingState.value) {
      case .saved:
        // avoid saving if nothing has changed
        return;
      case .saving:
        // avoid saving if already saving
        log.warning('saveToFile() called while already saving');
        return;
      case .waitingToSave:
        // continue
        _delayedSaveTimer?.cancel();
        savingState.value = .saving;
    }
    if (history.isCurrentStateSaved) return cancelAutosaveAndMarkSaved();

    await _renameFileNow();

    final filePath = coreInfo.filePath + Editor.extension;
    final Uint8List bson;
    final OrderedAssetCache assets;
    coreInfo.assetCache.allowRemovingAssets = false;
    try {
      (bson, assets) = coreInfo.saveToBinary(
        currentPageIndex: currentPageIndex,
      );
    } finally {
      coreInfo.assetCache.allowRemovingAssets = true;
    }
    try {
      await Future.wait([
        FileManager.writeFile(filePath, bson, awaitWrite: true),
        for (int i = 0; i < assets.length; ++i)
          assets
              .getBytes(i)
              .then(
                (bytes) => FileManager.writeFile(
                  '$filePath.$i',
                  bytes,
                  awaitWrite: true,
                ),
              ),
        FileManager.removeUnusedAssets(filePath, numAssets: assets.length),
      ]);
      savingState.value = .saved;
      history.markLastChangeAsSaved();
    } catch (e, st) {
      log.severe('Failed to save file: $e', e, st);
      savingState.value = .waitingToSave;
      if (kDebugMode) rethrow;
      return;
    }

    if (!mounted) return;
    final page = coreInfo.pages.first;
    final previewHeight = page.previewHeight(lineHeight: coreInfo.lineHeight);
    final thumbnailSize = Size(720, 720 * previewHeight / page.size.width);
    final thumbnail = await EditorExporter.screenshotPage(
      coreInfo: coreInfo,
      pageIndex: 0,
      rasterizeAllStrokes: true,
      targetSize: thumbnailSize,
      cropHeight: previewHeight,
      pixelRatio: 1,
    );
    final thumbnailPng = await thumbnail.toByteData(format: .png);
    thumbnail.dispose();
    await FileManager.writeFile(
      // Note that this ends with .sbn2.p
      '$filePath.p',
      thumbnailPng!.buffer.asUint8List(),
      awaitWrite: true,
    );
  }

  late final _filenameFormKey = GlobalKey<FormState>();
  late final filenameTextEditingController = TextEditingController();
  Timer? _renameTimer;
  void renameFile([String? _]) {
    _renameTimer?.cancel();
    _renameTimer = Timer(const Duration(seconds: 5), _renameFileNow);
  }

  Future<void> _renameFileNow() async {
    final newName = filenameTextEditingController.text.trim();
    if (newName == coreInfo.fileName) return;

    if (_filenameFormKey.currentState?.validate() ??
        _validateFilenameTextField(newName) == null) {
      coreInfo.filePath = await FileManager.moveFile(
        coreInfo.filePath + Editor.extension,
        newName.trim() + Editor.extension,
      );
      coreInfo.filePath = coreInfo.filePath.substring(
        0,
        coreInfo.filePath.lastIndexOf(Editor.extension),
      );
      needsNaming = false;
    }

    final actualName = coreInfo.fileName;
    if (actualName != newName) {
      // update text field if renamed differently
      filenameTextEditingController.value = filenameTextEditingController.value
          .copyWith(
            text: actualName,
            selection: TextSelection.fromPosition(
              TextPosition(offset: actualName.length),
            ),
            composing: TextRange.empty,
          );
    }
  }

  String? _validateFilenameTextField(String? newName) {
    if (newName == null) return null;
    return FileManager.validateFilename(newName);
  }

  int get _totalLaserStrokeCount {
    int count = 0;
    for (final page in coreInfo.pages) {
      count += page.laserStrokes.length;
    }
    return count;
  }

  static const _defaultAppBarOrder = <String>[
    'capture',
    'axis',
    'insertPage',
    'outline',
    'pages',
  ];

  Future<void> _openCustomizeAppBarDialog() async {
    final layout = parseOrderedLayout(
      stows.appBarLayoutJson.value,
      _defaultAppBarOrder,
    );
    const meta = <String, (String, IconData)>{
      'capture': ('框选截图', Icons.crop_free),
      'axis': ('横竖翻页切换', Icons.swap_vert),
      'insertPage': ('插入新页', Icons.insert_page_break),
      'outline': ('目录与书签', Icons.bookmarks_outlined),
      'pages': ('页面管理网格', Icons.grid_view),
    };
    final result = await showReorderItemsDialog(
      context: context,
      title: '自定义顶栏按钮',
      hintText: '拖动调整顺序，开关控制是否显示（“更多”按钮固定保留）',
      allowHide: true,
      defaultOrder: _defaultAppBarOrder,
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
      stows.appBarLayoutJson.value = encodeOrderedLayout(result);
    });
  }

  void _clearAllLaserStrokes() {
    var cleared = 0;
    for (final page in coreInfo.pages) {
      if (page.laserStrokes.isNotEmpty) {
        cleared += page.laserStrokes.length;
        page.laserStrokes.clear();
        page.redrawStrokes();
      }
    }
    if (mounted) {
      setState(() {});
      ToastBubble.show(
        context,
        message: cleared > 0 ? '已清空 $cleared 条激光笔迹' : '当前无激光笔迹',
        icon: Icons.cleaning_services_outlined,
      );
    }
  }

  /// Returns the page index and page-local coordinate at the center of the
  /// currently visible canvas viewport (works across vertical & horizontal
  /// scroll modes and any zoom scale).
  ({int pageIndex, Offset? localCenter}) _visibleCenterTarget() {
    final boundary = _canvasRepaintKey.currentContext?.findRenderObject()
        as RenderBox?;
    if (boundary != null && boundary.hasSize) {
      final viewportCenterGlobal = boundary.localToGlobal(
        boundary.size.center(Offset.zero),
      );
      final hitPage = onWhichPageIsFocalPoint(viewportCenterGlobal);
      if (hitPage != null) {
        final pageBox = coreInfo.pages[hitPage].renderBox;
        return (
          pageIndex: hitPage,
          localCenter: pageBox?.globalToLocal(viewportCenterGlobal),
        );
      }
    }
    final fallbackIdx = currentPageIndex.clamp(0, coreInfo.pages.length - 1);
    final pSize = coreInfo.pages[fallbackIdx].size;
    return (
      pageIndex: fallbackIdx,
      localCenter: Offset(pSize.width / 2, pSize.height / 2),
    );
  }

  Rect _buildPlacementRect({
    required Size pageSize,
    required Size? preferredSize,
    required Offset? localCenter,
  }) {
    if (preferredSize == null || preferredSize.isEmpty) return .zero;
    double w = preferredSize.width;
    double h = preferredSize.height;
    // Gently scale down only if larger than the destination page.
    if (w > pageSize.width * 0.96 || h > pageSize.height * 0.96) {
      final factor = min(
        (pageSize.width * 0.96) / w,
        (pageSize.height * 0.96) / h,
      );
      w *= factor;
      h *= factor;
    }
    final center = localCenter ?? Offset(pageSize.width / 2, pageSize.height / 2);
    final left = (center.dx - w / 2)
        .clamp(0.0, max(0.0, pageSize.width - w))
        .toDouble();
    final top = (center.dy - h / 2)
        .clamp(0.0, max(0.0, pageSize.height - h))
        .toDouble();
    return Rect.fromLTWH(left, top, w, h);
  }

  /// Prompts the user to pick photos from their device.
  /// Returns the number of photos picked.
  ///
  /// If [photoInfos] is provided, it will be used instead of the file picker.
  Future<int> _pickPhotos([
    List<_PhotoInfo>? photoInfos,
    int? targetPageIndex,
    Offset? targetLocalCenter,
    Size? preferredSize,
  ]) async {
    if (coreInfo.readOnly) return 0;

    final target = _visibleCenterTarget();
    final pageIndex = (targetPageIndex ?? target.pageIndex)
        .clamp(0, max(0, coreInfo.pages.length - 1))
        .toInt();
    final center = targetLocalCenter ?? target.localCenter;
    final destPageSize = coreInfo.pages[pageIndex].size;
    final placementRect = _buildPlacementRect(
      pageSize: destPageSize,
      preferredSize: preferredSize,
      localCenter: center,
    );

    photoInfos ??= await _pickPhotosWithFilePicker();
    if (photoInfos.isEmpty) return 0;

    /// Some Android platforms allow selecting a pdf here.
    /// Tell user to use the Import PDF function instead.
    var triedToPickPdf = false;

    final images = <EditorImage>[];
    for (final _PhotoInfo photoInfo in photoInfos) {
      if (photoInfo.extension.toLowerCase() == '.pdf') {
        triedToPickPdf = true;
        continue;
      } else if (photoInfo.extension.toLowerCase() == '.svg') {
        images.add(
          SvgEditorImage(
            id: coreInfo.nextImageId++,
            svgString: utf8.decode(photoInfo.bytes),
            svgFile: null,
            pageIndex: pageIndex,
            pageSize: destPageSize,
            dstRect: placementRect,
            onMoveImage: onMoveImage,
            onDeleteImage: onDeleteImage,
            onMiscChange: autosaveAfterDelay,
            onLoad: () => setState(() {}),
            assetCache: coreInfo.assetCache,
          ),
        );
      } else {
        images.add(
          PngEditorImage(
            id: coreInfo.nextImageId++,
            extension: photoInfo.extension,
            imageProvider: MemoryImage(photoInfo.bytes),
            pageIndex: pageIndex,
            pageSize: destPageSize,
            dstRect: placementRect,
            onMoveImage: onMoveImage,
            onDeleteImage: onDeleteImage,
            onMiscChange: autosaveAfterDelay,
            onLoad: () => setState(() {}),
            assetCache: coreInfo.assetCache,
          ),
        );
      }
    }

    if (images.isNotEmpty) {
      // use the Select tool so that the user can move the new image
      currentTool = Select.currentSelect;

      history.recordChange(HistoricAdd(strokes: const [], images: images));
      createPage(pageIndex);
      coreInfo.pages[pageIndex].images.addAll(images);
      if (mounted) setState(() {});
      autosaveAfterDelay();
    }

    if (triedToPickPdf && mounted) {
      await showDialog(
        context: context,
        builder: (context) => AdaptiveAlertDialog(
          title: Text(t.editor.photoPdfError.title),
          content: Text(t.editor.photoPdfError.message),
          actions: [
            CupertinoDialogAction(
              child: Text(t.common.done),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      );
    }

    return images.length;
  }

  Future<List<_PhotoInfo>> _pickPhotosWithFilePicker() async {
    final List<PlatformFile> files = await FilePicker.pickFiles(
      type: FileType.custom,
      // Taken from
      // https://github.com/brendan-duncan/image/blob/main/doc/formats.md
      // (plus .svg)
      allowedExtensions: [
        'jpg',
        'jpeg',
        'png',
        'gif',
        'tiff',
        'bmp',
        'tga',
        'ico',
        'pvrtc',
        'svg',
        'webp',
        'psd',
        'exr',
      ],
    );
    if (files.isEmpty) return const [];

    return Future.wait([
      for (final file in files)
        () async {
          final extension = p.extension(file.path ?? file.name);
          if (extension.isEmpty) return null;
          final bytes = await file.readAsBytes();
          return _PhotoInfo(bytes, extension);
        }(),
    ]).then((list) => list.nonNulls.toList());
  }

  /// Prompts the user to pick a PDF to import.
  /// Returns whether a PDF was picked.
  Future<bool> importPdf() async {
    if (coreInfo.readOnly) return false;
    if (!Editor.canRasterPdf) return false;

    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (file == null) return false;

    return importPdfFromFilePath(file.path!);
  }

  static const _htmlToPdfChannel = MethodChannel(
    'com.adilhanney.saber/html_to_pdf',
  );

  /// Prompts the user to pick an HTML file, configure print margins/formula
  /// protection, convert it silently to PDF via Android WebView, and import it.
  Future<bool> importHtml() async {
    if (!Editor.canRasterPdf) return false;
    final file = await FilePicker.pickFile(
      type: .custom,
      allowedExtensions: ['html', 'htm'],
    );
    if (file?.path == null) return false;
    return importHtmlFromFilePath(file!.path!);
  }

  Future<bool> importHtmlFromFilePath(String path) async {
    if (!Platform.isAndroid) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('当前仅 Android 端支持静默导入 HTML')),
        );
      }
      return false;
    }

    final fileName = p.basename(path);
    HtmlImportOptions? options;
    if (mounted) {
      options = await showDialog<HtmlImportOptions>(
        context: context,
        builder: (context) => HtmlImportDialog(fileName: fileName),
      );
      if (options == null) return false;
    } else {
      options = const HtmlImportOptions();
    }

    var loadingDialogOpen = false;
    if (mounted) {
      loadingDialogOpen = true;
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => const AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 16),
              Expanded(child: Text('正在排版 HTML 并等待公式渲染…')),
            ],
          ),
        ),
      );
    }

    void closeLoadingDialog() {
      if (!loadingDialogOpen || !mounted) return;
      loadingDialogOpen = false;
      Navigator.of(context, rootNavigator: true).pop();
    }

    try {
      final rawHtml = await File(path).readAsString();
      final printCss = HtmlImportHelper.buildPrintCss(options);
      final injectedHtml = HtmlImportHelper.injectPrintCss(rawHtml, printCss);
      final outputPdfPath =
          '${Directory.systemTemp.path}/saber_html_${DateTime.now().millisecondsSinceEpoch}.pdf';
      final parentDir = p.dirname(path);

      final result = await _htmlToPdfChannel.invokeMapMethod<String, dynamic>(
        'convertHtmlToPdf',
        <String, dynamic>{
          'htmlContent': injectedHtml,
          'baseUrl': 'file://$parentDir/',
          'outputPdfPath': outputPdfPath,
          'headingJs': HtmlImportHelper.buildHeadingBridgeJs(),
        },
      );

      final pdfPath = result?['pdfPath'] as String?;
      if (pdfPath == null || !File(pdfPath).existsSync()) {
        throw StateError('HTML 转换生成的 PDF 文件不存在');
      }

      final startPageIndex = coreInfo.pages.length - 1;
      final imported = await importPdfFromFilePath(pdfPath);
      if (!imported) {
        closeLoadingDialog();
        return false;
      }

      // Extract h1~h3 headings and map them onto the imported PDF pages.
      final rawHeadingsJson = result?['headingsJson'] as String?;
      var headingCount = 0;
      if (rawHeadingsJson != null && rawHeadingsJson.isNotEmpty) {
        final decoded = jsonDecode(rawHeadingsJson);
        final headings = HtmlImportHelper.normalizeHeadings(decoded);
        if (headings.isNotEmpty) {
          final pdfPageCount = (coreInfo.pages.length - 1) - startPageIndex;
          final shouldWrap = coreInfo.outline.isNotEmpty;
          final nodes = HtmlImportHelper.headingsToOutlineNodes(
            headings,
            pageOffset: startPageIndex,
            pdfPageCount: pdfPageCount,
            totalPageCount: coreInfo.pages.length,
            pdfSourceKey: path,
            wrapInGroupTitle: shouldWrap ? fileName : null,
          );
          coreInfo.outline.addAll(nodes);
          headingCount = headings.length;
          if (mounted) setState(() {});
          autosaveAfterDelay();
        }
      }

      closeLoadingDialog();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              headingCount > 0
                  ? '已导入 HTML（提取 $headingCount 个标题书签）'
                  : '已导入 HTML 为 PDF 笔记',
            ),
          ),
        );
      }
      return true;
    } catch (e, st) {
      log.warning('Failed to import HTML from $path: $e', e, st);
      closeLoadingDialog();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('HTML 导入失败：$e')),
        );
      }
      return false;
    }
  }

  Future<bool> importPdfFromFilePath(String path) async {
    final pdfDocument = await coreInfo.assetCache.pdfDocumentCache.load(path);
    if (pdfDocument.pages.isEmpty) {
      return false;
    }

    // insert before the empty page
    final startPageIndex = coreInfo.pages.length - 1;
    final newPages = <EditorPage>[];

    for (final pdfPage in pdfDocument.pages) {
      assert(pdfPage.pageNumber >= 1, 'pdfrx page numbers start at 1');

      // Resize to a similar size to other pages
      final pageSize = EditorPage.normalizePageSize(
        pdfPage.width,
        pdfPage.height,
      );

      final pageIndex = coreInfo.pages.length - 1;
      final page = EditorPage(
        size: pageSize,
        backgroundImage: PdfEditorImage(
          id: coreInfo.nextImageId++,
          pdfBytes: null,
          pdfFile: File(path),
          pdfPage: pdfPage.pageNumber - 1,
          pageIndex: pageIndex,
          pageSize: pageSize,
          naturalSize: pdfPage.size,
          onMoveImage: onMoveImage,
          onDeleteImage: onDeleteImage,
          onMiscChange: autosaveAfterDelay,
          onLoad: () => setState(() {}),
          assetCache: coreInfo.assetCache,
        ),
      );
      coreInfo.pages.insert(pageIndex, page);
      listenToQuillChanges(page.quill, pageIndex);
      newPages.add(page);
    }

    history.recordChange(
      HistoricMultiplePageInsert(pageIndex: startPageIndex, pages: newPages),
    );

    // EXP-02: Preserve original PDF bookmarks/outline tree.
    NoteOutlineUtils.remapOnInsert(
      coreInfo.outline,
      insertIndex: startPageIndex,
      count: newPages.length,
    );
    try {
      final pdfOutline = await pdfDocument.loadOutline();
      if (pdfOutline.isNotEmpty) {
        final shouldWrap =
            NoteOutlineUtils.hasPdfOutline(coreInfo.outline) ||
            coreInfo.outline.isNotEmpty;
        final converted = NoteOutlineUtils.fromPdfOutline(
          pdfOutline,
          pageOffset: startPageIndex,
          pdfPageCount: pdfDocument.pages.length,
          totalPageCount: coreInfo.pages.length,
          pdfSourceKey: path,
          wrapInGroupTitle: shouldWrap ? p.basename(path) : null,
        );
        coreInfo.outline.addAll(converted);
      }
    } catch (e, st) {
      log.warning('Failed to load PDF outline from $path: $e', e, st);
    }

    if (mounted) setState(() {});

    autosaveAfterDelay();

    return true;
  }

  Future paste() async {
    // Fast path: if the user just copied a screenshot inside Saber without
    // leaving the app, enter tap-to-place mode directly with the exact
    // captured logical size (no slow ContentProvider round-trip).
    if (_preferInAppCapture && _lastCapturedPng != null) {
      setState(() {
        _pendingPaste = (
          bytes: _lastCapturedPng!,
          extension: '.png',
          preferredSize: _lastCapturedLogicalSize,
        );
      });
      return;
    }

    /// Maps image formats to their file extension.
    const Map<SimpleFileFormat, String> formats = {
      Formats.png: '.png',
      Formats.jpeg: '.jpeg',
      Formats.webp: '.webp',
      Formats.gif: '.gif',
      Formats.bmp: '.bmp',
      Formats.tiff: '.tiff',
      Formats.ico: '.ico',
      Formats.svg: '.svg',
    };

    final List<_PhotoInfo> photoInfos = [];
    try {
      final reader = await SystemClipboard.instance?.read().timeout(
        const Duration(milliseconds: 900),
      );
      if (reader != null) {
        final completers = <Completer<void>>[];
        for (final format in formats.keys) {
          if (!reader.canProvide(format)) continue;
          final done = Completer<void>();
          completers.add(done);
          final progress = reader.getFile(format, (file) async {
            try {
              final builder = BytesBuilder(copy: false);
              await for (final chunk in file.getStream()) {
                builder.add(chunk);
              }
              final bytes = builder.takeBytes();
              if (bytes.isEmpty) {
                log.warning('Pasted empty file: $file (${formats[format]})');
                return;
              }
              final String extension;
              if (file.fileName != null && file.fileName!.contains('.')) {
                extension = file.fileName!.substring(
                  file.fileName!.lastIndexOf('.'),
                );
              } else {
                extension = formats[format]!;
              }
              photoInfos.add(_PhotoInfo(bytes, extension));
            } catch (e) {
              log.warning('Clipboard image read failed: $e');
            } finally {
              if (!done.isCompleted) done.complete();
            }
          });
          if (progress == null) {
            if (!done.isCompleted) done.complete();
          } else {
            // Only grab the first matching image format to avoid duplicate reads
            // and multi-format IPC stalls on Samsung One UI.
            break;
          }
        }
        if (completers.isNotEmpty) {
          await Future.wait(completers.map((c) => c.future)).timeout(
            const Duration(milliseconds: 1500),
            onTimeout: () => const [],
          );
        }
      }
    } catch (e) {
      log.fine('Clipboard read timed out or failed: $e');
    }

    if (photoInfos.isEmpty && _lastCapturedPng != null) {
      setState(() {
        _pendingPaste = (
          bytes: _lastCapturedPng!,
          extension: '.png',
          preferredSize: _lastCapturedLogicalSize,
        );
      });
      return;
    }

    if (photoInfos.isEmpty) {
      if (mounted) {
        ToastBubble.show(
          context,
          message: '剪贴板暂无图片',
          icon: Icons.content_paste_off_outlined,
          duration: const Duration(milliseconds: 1300),
        );
      }
      return;
    }

    final first = photoInfos.first;
    setState(() {
      _pendingPaste = (
        bytes: first.bytes,
        extension: first.extension,
        preferredSize: null,
      );
    });
  }

  Future exportAsPdf(BuildContext context) async {
    final pdf = await EditorExporter.generatePdf(coreInfo, context);
    final bytes = await pdf.save();
    if (!context.mounted) return;
    await FileManager.exportFile(
      '${coreInfo.fileName}.pdf',
      bytes,
      context: context,
    );
  }

  /// Exports the current note as an SBA (Saber Archive) file.
  Future exportAsSba(BuildContext context) async {
    final sba = await coreInfo.saveToSba(currentPageIndex: currentPageIndex);
    if (!context.mounted) return;
    await FileManager.exportFile(
      '${coreInfo.fileName}.sba',
      Uint8List.fromList(sba),
      context: context,
    );
  }

  /// Exports the current page as a PNG image file.
  ///
  /// This captures the canvas natively via [EditorExporter.screenshotPage],
  /// which guarantees the correct background color and omits UI elements
  /// like selection bounds or the text cursor. It computes a dynamic [pixelRatio]
  /// to ensure high quality while averting Out-Of-Memory exceptions on large canvases.
  Future exportAsPng(BuildContext context) async {
    final page = coreInfo.pages[currentPageIndex];

    const maxRasterizableSize = 3000.0;
    var targetPixelRatio = maxRasterizableSize / page.size.longestSide;
    if (targetPixelRatio > 1) targetPixelRatio = 1;

    try {
      final image = await EditorExporter.screenshotPage(
        coreInfo: coreInfo,
        pageIndex: currentPageIndex,
        rasterizeAllStrokes: true,
        pixelRatio: targetPixelRatio,
      );
      final pngBytes = await image.toByteData(format: .png);
      image.dispose();

      if (!context.mounted) return;
      await FileManager.exportFile(
        '${coreInfo.fileName}_page_${currentPageIndex + 1}.png',
        pngBytes!.buffer.asUint8List(),
        isImage: true,
        context: context,
      );
    } catch (e, st) {
      log.severe('Failed to export PNG', e, st);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final platform = Theme.of(context).platform;
    final isToolbarVertical =
        stows.editorToolbarAlignment.value == .left ||
        stows.editorToolbarAlignment.value == .right;

    final Widget canvas = NotificationListener<PdfLinkJumpNotification>(
      onNotification: (notification) {
        _handlePdfLinkJump(notification);
        return true;
      },
      child: CanvasGestureDetector(
      key: _canvasGestureDetectorKey,
      filePath: coreInfo.filePath,
      isDrawGesture: isDrawGesture,
      onInteractionEnd: onInteractionEnd,
      onDrawStart: onDrawStart,
      onDrawUpdate: onDrawUpdate,
      onDrawEnd: onDrawEnd,
      onHovering: onHovering,
      onHoveringEnd: onHoveringEnd,
      onStylusButtonChanged: onStylusButtonChanged,
      updatePointerData: updatePointerData,
      undo: undo,
      redo: redo,
      pages: coreInfo.pages,
      initialPageIndex: coreInfo.initialPageIndex,
      pageBuilder: pageBuilder,
      isTextEditing: () => currentTool == Tool.textEditing,
      scrollAxis: stows.editorScrollAxis.value,
      onAppendPage: _appendNewPageAndScroll,
      onQuickTap: _handleQuickTap,
      onHoverPosition: _handleHoverPosition,
      placeholderPageBuilder: (BuildContext context, int pageIndex) {
        return Canvas(
          path: coreInfo.filePath,
          page: coreInfo.pages[pageIndex],
          pageIndex: 0,
          textEditing: false,
          coreInfo: EditorCoreInfo.placeholder,
          currentStroke: null,
          currentStrokeDetectedShape: null,
          currentSelection: null,
          placeholder: true,
          setAsBackground: null,
          currentTool: currentTool,
          currentScale: double.minPositive,
        );
      },
      transformationController: _transformationController,
      ),
    );

    final readonlyBanner = ReadOnlyBanner(
      coreInfo.readOnlyReason,
      action: coreInfo.readOnlyReason == .versionTooNew
          ? showVersionTooNewDialog
          : null,
    );

    final Widget toolbar = Collapsible(
      axis: isToolbarVertical ? .horizontal : .vertical,
      collapsed:
          DynamicMaterialApp.isFullscreen &&
          !stows.editorToolbarShowInFullscreen.value,
      maintainState: true,
      child: SafeArea(
        bottom: stows.editorToolbarAlignment.value != .up,
        child: Toolbar(
          readOnly: coreInfo.readOnly,
          setTool: (tool) {
            // Clear any temporary S Pen eraser state when user picks a tool.
            _tempEraserActive = false;
            _pendingTempEraserExit = false;
            _toolBeforeTempEraser = null;
            stylusButtonWasPressed = false;
            if (tool is! Eraser) {
              _hoverIdleTimer?.cancel();
              _eraserCursor.value = null;
            }
            // Allow EraserModal to update size/mode live without toggling off.

            currentTool = tool;

            if (tool is Highlighter) {
              Highlighter.currentHighlighter = tool;
            } else if (tool is Pencil) {
              Pencil.currentPencil = tool;
            } else if (tool is ShapePen) {
              ShapePen.currentShapePen = tool;
            } else if (tool is Pen) {
              Pen.currentPen = tool;
            }

            if (mounted) setState(() {});
          },
          currentTool: currentTool,
          duplicateSelection: () {
            final select = currentTool as Select;
            if (!select.doneSelecting) return;

            setState(() {
              final page = coreInfo.pages[select.selectResult.pageIndex];
              final strokes = select.selectResult.strokes;
              final images = select.selectResult.images;

              const duplicationFeedbackOffset = Offset(25, -25);

              final duplicatedStrokes = strokes.map((stroke) {
                return stroke.copy()..shift(duplicationFeedbackOffset);
              }).toList();

              final duplicatedImages = images.map((image) {
                return image.copy()
                  ..id = coreInfo.nextImageId++
                  ..dstRect.shift(duplicationFeedbackOffset);
              }).toList();

              page.strokes.addAll(duplicatedStrokes);
              page.images.addAll(duplicatedImages);

              select.selectResult = select.selectResult.copyWith(
                strokes: duplicatedStrokes,
                images: duplicatedImages,
                path: select.selectResult.path.shift(duplicationFeedbackOffset),
              );

              history.recordChange(
                HistoricAdd(
                  strokes: duplicatedStrokes,
                  images: duplicatedImages,
                ),
              );
              autosaveAfterDelay();
            });
          },
          deleteSelection: () {
            final select = currentTool as Select;
            if (!select.doneSelecting) {
              return;
            }

            setState(() {
              final page = coreInfo.pages[select.selectResult.pageIndex];
              final strokes = select.selectResult.strokes;
              final images = select.selectResult.images;

              for (final stroke in strokes) {
                page.strokes.remove(stroke);
              }
              for (final image in images) {
                page.images.remove(image);
              }

              select.unselect();

              history.recordChange(
                HistoricDelete(strokes: strokes, images: images),
              );
              autosaveAfterDelay();
            });
          },
          setColor: (color) {
            setState(() {
              stows.recentColors.save(color);

              if (currentTool is Highlighter) {
                (currentTool as Highlighter).color = color.withAlpha(
                  Highlighter.alpha,
                );
              } else if (currentTool is Pen) {
                (currentTool as Pen).color = color;
              } else if (currentTool is Select) {
                // Changes color of selected strokes
                final select = currentTool as Select;
                if (select.doneSelecting) {
                  final strokes = select.selectResult.strokes;

                  final colorChanges = <Stroke, Change<Color>>{};
                  for (final stroke in strokes) {
                    colorChanges[stroke] = Change(
                      previous: stroke.color,
                      current: color,
                    );
                    stroke.color = color;
                  }

                  history.recordChange(
                    HistoricColorChange(
                      pageIndex: strokes.first.pageIndex,
                      colorChanges: colorChanges,
                    ),
                  );
                  autosaveAfterDelay();
                }
              }
            });
          },
          quillFocus: quillFocus,
          textEditing: currentTool == Tool.textEditing,
          toggleTextEditing: () => setState(() {
            if (currentTool == Tool.textEditing) {
              currentTool = Pen.currentPen;
              for (final page in coreInfo.pages) {
                // unselect text, but maintain cursor position
                page.quill.controller.moveCursorToPosition(
                  page.quill.controller.selection.extentOffset,
                );
                page.quill.focusNode.unfocus();
              }
            } else {
              currentTool = Tool.textEditing;
              quillFocus.value = coreInfo.pages[currentPageIndex].quill
                ..focusNode.requestFocus();
            }
          }),
          undo: undo,
          isUndoPossible: history.canUndo,
          redo: redo,
          isRedoPossible: history.canRedo,
          toggleFingerDrawing: () {
            stows.editorFingerDrawing.value = !stows.editorFingerDrawing.value;
            lastSeenPointerCount = 0;
          },
          pickPhoto: _pickPhotos,
          paste: paste,
          exportAsSba: exportAsSba,
          exportAsPdf: exportAsPdf,
          exportAsPng: exportAsPng,
          clearLaserStrokes: _clearAllLaserStrokes,
          openPluginCenter: _openPluginCenter,
        ),
      ),
    );

    final Widget capturedCanvas = RepaintBoundary(
      key: _canvasRepaintKey,
      child: canvas,
    );

    final Widget body;
    if (isToolbarVertical) {
      final editorToolbarAlignment = stows.editorToolbarAlignment.value;
      body = Row(
        textDirection: editorToolbarAlignment == .left ? .ltr : .rtl,
        children: [
          toolbar,
          Expanded(
            child: Column(
              children: [
                Expanded(
                  child: SafeArea(
                    left: editorToolbarAlignment != .left,
                    right: editorToolbarAlignment != .right,
                    child: capturedCanvas,
                  ),
                ),
                readonlyBanner,
              ],
            ),
          ),
        ],
      );
    } else {
      final editorToolbarAlignment = stows.editorToolbarAlignment.value;
      body = Column(
        verticalDirection: editorToolbarAlignment == .up ? .up : .down,
        children: [
          Expanded(
            child: SafeArea(
              top: editorToolbarAlignment != .up,
              bottom: editorToolbarAlignment != .down,
              child: capturedCanvas,
            ),
          ),
          toolbar,
          readonlyBanner,
        ],
      );
    }

    return ValueListenableBuilder(
      valueListenable: savingState,
      builder: (context, savingState, child) {
        // don't allow user to go back until saving is done
        return PopScope(
          canPop: savingState == .saved,
          onPopInvokedWithResult: (didPop, _) {
            switch (savingState) {
              case .waitingToSave:
                assert(!didPop);
                saveToFile(); // trigger save now
                snackBarNeedsToSaveBeforeExiting();
              case .saving:
                assert(!didPop);
                snackBarNeedsToSaveBeforeExiting();
              case .saved:
                break;
            }
          },
          child: child!,
        );
      },
      child: Scaffold(
        appBar: DynamicMaterialApp.isFullscreen
            ? null
            : AppBar(
                toolbarHeight: kToolbarHeight,
                title: widget.customTitle != null
                    ? Text(widget.customTitle!)
                    : Form(
                        key: _filenameFormKey,
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        child: TextFormField(
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                          ),
                          controller: filenameTextEditingController,
                          onChanged: renameFile,
                          autofocus: needsNaming,
                          validator: _validateFilenameTextField,
                        ),
                      ),
                leading: SaveIndicator(
                  savingState: savingState,
                  triggerSave: saveToFile,
                ),
                actions: () {
                  final appBarLayout = parseOrderedLayout(
                    stows.appBarLayoutJson.value,
                    _defaultAppBarOrder,
                  );
                  final actionMap = <String, Widget>{
                    'capture': IconButton(
                      icon: const Icon(Icons.crop_free),
                      tooltip: '框选截图',
                      onPressed: () => setState(() {
                        _isCapturingRegion = !_isCapturingRegion;
                      }),
                    ),
                    'axis': IconButton(
                      icon: Icon(
                        stows.editorScrollAxis.value == Axis.vertical
                            ? Icons.swap_vert
                            : Icons.swap_horiz,
                      ),
                      tooltip: stows.editorScrollAxis.value == Axis.vertical
                          ? '切换为横向左右翻页'
                          : '切换为纵向连续滚动',
                      onPressed: () {
                        final next =
                            stows.editorScrollAxis.value == Axis.vertical
                            ? Axis.horizontal
                            : Axis.vertical;
                        _changeScrollAxis(next);
                      },
                    ),
                    'insertPage': IconButton(
                      icon: const AdaptiveIcon(
                        icon: Icons.insert_page_break,
                        cupertinoIcon: CupertinoIcons.add,
                      ),
                      tooltip: t.editor.menu.insertPage,
                      onPressed: () => setState(() {
                        final currentPageIndex = this.currentPageIndex;
                        final size = MediaQuery.sizeOf(context);
                        insertPageAfter(currentPageIndex);
                        CanvasGestureDetector.scrollToPage(
                          pageIndex: currentPageIndex + 1,
                          pages: coreInfo.pages,
                          screenWidth: size.width,
                          screenHeight: size.height,
                          axis: stows.editorScrollAxis.value,
                          transformationController: _transformationController,
                        );
                      }),
                    ),
                    'outline': IconButton(
                      icon: Badge(
                        isLabelVisible: coreInfo.outline.isNotEmpty,
                        smallSize: 8,
                        child: const AdaptiveIcon(
                          icon: Icons.bookmarks_outlined,
                          cupertinoIcon: CupertinoIcons.bookmark,
                        ),
                      ),
                      tooltip: '目录与书签',
                      onPressed: _openOutlineSheet,
                    ),
                    'pages': IconButton(
                      icon: const AdaptiveIcon(
                        icon: Icons.grid_view,
                        cupertinoIcon: CupertinoIcons.rectangle_grid_2x2,
                      ),
                      tooltip: t.editor.pages,
                      onPressed: () {
                        showDialog(
                          context: context,
                          builder: (context) => AdaptiveAlertDialog(
                            title: Text(t.editor.pages),
                            content: pageManager(context),
                            actions: const [],
                          ),
                        );
                      },
                    ),
                  };
                  return <Widget>[
                    for (final id in appBarLayout.order)
                      if (!appBarLayout.hidden.contains(id) &&
                          actionMap.containsKey(id))
                        actionMap[id]!,
                    IconButton(
                      icon: const AdaptiveIcon(
                        icon: Icons.more_vert,
                        cupertinoIcon: CupertinoIcons.ellipsis_vertical,
                      ),
                      onPressed: () {
                        showModalBottomSheet(
                          context: context,
                          builder: (context) => bottomSheet(context),
                          isScrollControlled: true,
                          showDragHandle: true,
                          backgroundColor: colorScheme.surface,
                          constraints: const BoxConstraints(maxWidth: 500),
                        );
                      },
                    ),
                  ];
                }(),
              ),
        body: Stack(
          key: _bodyStackKey,
          children: [
            body,
            EraserCursorOverlay(cursorListenable: _eraserCursor),
            ShapePreviewOverlay(previewListenable: _shapePreview),
            FloatingPomodoroOverlay(
              controller: PomodoroController.instance,
              onAddBookmark: _addPluginBookmark,
            ),
            if (_isCapturingRegion)
              RegionCaptureOverlay(
                onCapture: _handleRegionCapture,
                onCancel: () => setState(() => _isCapturingRegion = false),
              ),
            if (_pendingPaste != null)
              Positioned(
                top: 12,
                left: 16,
                right: 16,
                child: Center(
                  child: Material(
                    elevation: 6,
                    borderRadius: BorderRadius.circular(24),
                    color: colorScheme.primaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.only(
                        left: 14,
                        right: 6,
                        top: 4,
                        bottom: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.touch_app_outlined,
                            size: 16,
                            color: colorScheme.onPrimaryContainer,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '轻点页面选择粘贴位置',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colorScheme.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          TextButton(
                            onPressed: () async {
                              final pending = _pendingPaste;
                              if (pending == null) return;
                              setState(() => _pendingPaste = null);
                              final target = _visibleCenterTarget();
                              await _pickPhotos(
                                [_PhotoInfo(pending.bytes, pending.extension)],
                                target.pageIndex,
                                target.localCenter,
                                pending.preferredSize,
                              );
                            },
                            child: const Text('居中贴入'),
                          ),
                          IconButton(
                            tooltip: '取消粘贴',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.close,
                              size: 18,
                              color: colorScheme.onPrimaryContainer,
                            ),
                            onPressed: () =>
                                setState(() => _pendingPaste = null),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (_totalLaserStrokeCount > 0 &&
                stows.laserPointerMode.value == LaserPointerMode.persistent)
              Positioned(
                bottom: 84,
                right: 16,
                child: SafeArea(
                  child: Material(
                    elevation: 4,
                    borderRadius: BorderRadius.circular(24),
                    color: colorScheme.errorContainer,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: _clearAllLaserStrokes,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.cleaning_services_outlined,
                              size: 15,
                              color: colorScheme.onErrorContainer,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '清除激光 ($_totalLaserStrokeCount)',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: colorScheme.onErrorContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (_showJumpBackPill && _jumpBackStack.isNotEmpty)
              Positioned(
                bottom: 84,
                left: 16,
                child: SafeArea(
                  child: Material(
                    elevation: 4,
                    borderRadius: BorderRadius.circular(24),
                    color: colorScheme.primaryContainer,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: _jumpBackFromHistory,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.arrow_back,
                              size: 16,
                              color: colorScheme.onPrimaryContainer,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '返回第 ${_jumpBackStack.last.pageIndex + 1} 页',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: colorScheme.onPrimaryContainer,
                              ),
                            ),
                            const SizedBox(width: 4),
                            GestureDetector(
                              onTap: () => setState(() {
                                _jumpBackHideTimer?.cancel();
                                _showJumpBackPill = false;
                              }),
                              child: Icon(
                                Icons.close,
                                size: 15,
                                color: colorScheme.onPrimaryContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        floatingActionButton:
            (DynamicMaterialApp.isFullscreen &&
                !stows.editorToolbarShowInFullscreen.value)
            ? FloatingActionButton(
                shape: platform.isCupertino ? const CircleBorder() : null,
                onPressed: () {
                  DynamicMaterialApp.setFullscreen(false, updateSystem: true);
                },
                child: const Icon(Icons.fullscreen_exit),
              )
            : null,
      ),
    );
  }

  void snackBarNeedsToSaveBeforeExiting() {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(t.editor.needsToSaveBeforeExiting)));
  }

  Widget bottomSheet(BuildContext context) {
    final Brightness brightness = Theme.brightnessOf(context);
    final invert = stows.editorAutoInvert.value && brightness == .dark;
    final int currentPageIndex = this.currentPageIndex;

    return EditorBottomSheet(
      invert: invert,
      coreInfo: coreInfo,
      currentPageIndex: currentPageIndex,
      setBackgroundPattern: (pattern) => setState(() {
        if (coreInfo.readOnly) return;
        final previous = coreInfo.backgroundPattern;
        coreInfo.backgroundPattern = pattern;
        stows.lastBackgroundPattern.value = pattern;
        history.recordChange(
          HistoricBackgroundPatternChange(
            pageIndex: currentPageIndex,
            change: Change(previous: previous, current: pattern),
          ),
        );
        autosaveAfterDelay();
      }),
      setLineHeight: (lineHeight) => setState(() {
        if (coreInfo.readOnly) return;
        coreInfo.lineHeight = lineHeight;
        stows.lastLineHeight.value = lineHeight;
        autosaveAfterDelay();
      }),
      setLineThickness: (lineThickness) => setState(() {
        if (coreInfo.readOnly) return;
        coreInfo.lineThickness = lineThickness;
        stows.lastLineThickness.value = lineThickness;
        autosaveAfterDelay();
      }),
      removeBackgroundImage: () => setState(() {
        if (coreInfo.readOnly) return;

        final page = coreInfo.pages[currentPageIndex];
        if (page.backgroundImage == null) return;
        page.images.add(page.backgroundImage!);
        page.backgroundImage = null;

        autosaveAfterDelay();
      }),
      redrawImage: () => setState(() {}),
      clearPage: () {
        clearPage(currentPageIndex);
      },
      clearAllPages: clearAllPages,
      redrawAndSave: () => setState(() {
        if (coreInfo.readOnly) return;
        autosaveAfterDelay();
      }),
      pickPhotos: _pickPhotos,
      importPdf: importPdf,
      importHtml: importHtml,
      canRasterPdf: Editor.canRasterPdf,
      getIsWatchingServer: () => _watchServerTimer?.isActive ?? false,
      setIsWatchingServer: (bool watch) {
        if (watch) {
          _watchServerTimer ??= Timer.periodic(
            const Duration(seconds: 5),
            (_) => _refreshCurrentNote(),
          );
          if (coreInfo.readOnlyReason != .watchingServer) {
            assert(coreInfo.readOnlyReason == null);
            coreInfo.readOnlyReason = .watchingServer;
            if (mounted) setState(() {});
          }
        } else {
          _watchServerTimer?.cancel();
          _watchServerTimer = null;
          if (coreInfo.readOnlyReason == .watchingServer) {
            coreInfo.readOnlyReason = null;
            if (mounted) setState(() {});
          }
        }
      },
      onChangeScrollAxis: _changeScrollAxis,
      onOpenOutline: _openOutlineSheet,
      onCustomizeAppBar: _openCustomizeAppBarDialog,
      onOpenSaberPack: () {
        showDialog<void>(
          context: context,
          builder: (_) => SaberPackDialog(
            onChanged: () {
              if (mounted) setState(() {});
            },
          ),
        );
      },
      onImportBackgroundTemplate: _importBackgroundTemplate,
      onOpenPluginCenter: _openPluginCenter,
    );
  }

  Future<void> _importBackgroundTemplate() async {
    if (coreInfo.readOnly) return;
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg', 'webp', 'svg'],
    );
    if (file == null || !mounted) return;
    final ext = p.extension(file.path ?? file.name).toLowerCase();
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty || !mounted) return;

    final applyAll = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('应用背景模板'),
        content: Text('已选择「${file.name}」，要应用到哪一页？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('仅当前页'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('所有页面'),
          ),
        ],
      ),
    );
    if (applyAll == null || !mounted) return;

    final targetIndices = applyAll
        ? [for (int i = 0; i < coreInfo.pages.length; i++) i]
        : [_visibleCenterTarget().pageIndex];

    for (final idx in targetIndices) {
      final page = coreInfo.pages[idx];
      final EditorImage bgImage = ext == '.svg'
          ? SvgEditorImage(
              id: coreInfo.nextImageId++,
              svgString: utf8.decode(bytes),
              svgFile: null,
              pageIndex: idx,
              pageSize: page.size,
              backgroundFit: .fill,
              onMoveImage: onMoveImage,
              onDeleteImage: onDeleteImage,
              onMiscChange: autosaveAfterDelay,
              onLoad: () {
                if (mounted) setState(() {});
              },
              assetCache: coreInfo.assetCache,
            )
          : PngEditorImage(
              id: coreInfo.nextImageId++,
              extension: ext.isEmpty ? '.png' : ext,
              imageProvider: MemoryImage(bytes),
              pageIndex: idx,
              pageSize: page.size,
              backgroundFit: .fill,
              onMoveImage: onMoveImage,
              onDeleteImage: onDeleteImage,
              onMiscChange: autosaveAfterDelay,
              onLoad: () {
                if (mounted) setState(() {});
              },
              assetCache: coreInfo.assetCache,
            );
      page.backgroundImage = bgImage;
    }

    if (mounted) {
      setState(() {});
      ToastBubble.show(
        context,
        message: applyAll
            ? '已应用模板到全部 ${targetIndices.length} 页'
            : '已应用模板到第 ${targetIndices.first + 1} 页',
        icon: Icons.wallpaper_outlined,
      );
    }
    autosaveAfterDelay();
  }

  void _handlePdfLinkJump(PdfLinkJumpNotification notification) {
    final targetPdfIndex = notification.targetPdfPageNumber - 1;
    for (int i = 0; i < coreInfo.pages.length; i++) {
      final bg = coreInfo.pages[i].backgroundImage;
      if (bg is! PdfEditorImage) continue;
      final key = bg.pdfFile?.path ?? 'inline_pdf_${bg.id}.pdf';
      if (key == notification.pdfSourceKey && bg.pdfPage == targetPdfIndex) {
        jumpToPage(i, yRatio: notification.targetYRatio);
        return;
      }
    }
    final fallback = targetPdfIndex.clamp(0, coreInfo.pages.length - 1);
    jumpToPage(fallback, yRatio: notification.targetYRatio);
  }

  Future<void> _handleRegionCapture(
    RegionCaptureSelection selection,
    RegionCaptureAction action,
  ) async {
    try {
      final globalRect = selection.globalRect;
      final boundary = _canvasRepaintKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null || !boundary.hasSize) {
        throw StateError('画布尚未准备好，请稍后再试');
      }

      // Capture directly from the live GPU RepaintBoundary (no widget tree
      // rebuild, no PDF re-rasterize, no 200ms export delay).
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final captureRatio = min(dpr, 1.75).clamp(1.0, 2.0);
      final fullImage = await boundary.toImage(pixelRatio: captureRatio);

      final Rect cropRect;
      if (selection.mode == RegionCaptureMode.fullPage) {
        final pageBox = coreInfo.pages[currentPageIndex].renderBox;
        if (pageBox != null && pageBox.hasSize) {
          final tl = boundary.globalToLocal(pageBox.localToGlobal(Offset.zero));
          final br = boundary.globalToLocal(
            pageBox.localToGlobal(pageBox.size.bottomRight(Offset.zero)),
          );
          cropRect = Rect.fromLTRB(
            tl.dx.clamp(0.0, boundary.size.width),
            tl.dy.clamp(0.0, boundary.size.height),
            br.dx.clamp(0.0, boundary.size.width),
            br.dy.clamp(0.0, boundary.size.height),
          );
        } else {
          cropRect = Offset.zero & boundary.size;
        }
      } else {
        final localTopLeft = boundary.globalToLocal(globalRect.topLeft);
        final localBottomRight = boundary.globalToLocal(globalRect.bottomRight);
        cropRect = Rect.fromLTRB(
          localTopLeft.dx.clamp(0.0, boundary.size.width),
          localTopLeft.dy.clamp(0.0, boundary.size.height),
          localBottomRight.dx.clamp(0.0, boundary.size.width),
          localBottomRight.dy.clamp(0.0, boundary.size.height),
        );
      }

      if (cropRect.width < 4 || cropRect.height < 4) {
        fullImage.dispose();
        throw StateError('选区未落在页面内');
      }

      final srcRect = Rect.fromLTRB(
        cropRect.left * captureRatio,
        cropRect.top * captureRatio,
        cropRect.right * captureRatio,
        cropRect.bottom * captureRatio,
      );
      final outW = srcRect.width.round().clamp(1, 2800);
      final outH = srcRect.height.round().clamp(1, 2800);

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      if (selection.mode == RegionCaptureMode.lasso &&
          selection.globalLassoPoints.length >= 3) {
        final clipPts = selection.globalLassoPoints.map((gp) {
          final lp = boundary.globalToLocal(gp);
          return Offset(
            (lp.dx - cropRect.left) * captureRatio,
            (lp.dy - cropRect.top) * captureRatio,
          );
        }).toList();
        canvas.clipPath(ui.Path()..addPolygon(clipPts, true));
      }
      canvas.drawImageRect(
        fullImage,
        srcRect,
        Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        Paint(),
      );
      final picture = recorder.endRecording();
      final cropped = await picture.toImage(outW, outH);
      final pngData = await cropped.toByteData(format: ui.ImageByteFormat.png);
      picture.dispose();
      cropped.dispose();
      fullImage.dispose();

      if (pngData == null) throw StateError('PNG 编码失败');
      final bytes = pngData.buffer.asUint8List();

      // Compute exact page-local logical size matching the drawn box/lasso so
      // pasting keeps the exact original visual size instead of filling page width.
      final srcPageIdx = selection.mode == RegionCaptureMode.fullPage
          ? _visibleCenterTarget().pageIndex
          : (onWhichPageIsFocalPoint(globalRect.center) ??
                _visibleCenterTarget().pageIndex);
      final srcPageBox = coreInfo.pages[srcPageIdx].renderBox;
      Size capturedLogicalSize;
      if (srcPageBox != null && srcPageBox.hasSize) {
        final localTl = srcPageBox.globalToLocal(globalRect.topLeft);
        final localBr = srcPageBox.globalToLocal(globalRect.bottomRight);
        capturedLogicalSize = Size(
          (localBr.dx - localTl.dx).abs(),
          (localBr.dy - localTl.dy).abs(),
        );
      } else {
        final scale = _transformationController.value.approxScale;
        capturedLogicalSize = Size(
          cropRect.width / max(scale, 0.1),
          cropRect.height / max(scale, 0.1),
        );
      }
      if (capturedLogicalSize.isEmpty) {
        capturedLogicalSize = Size(cropRect.width, cropRect.height);
      }

      if (action == RegionCaptureAction.copy) {
        _lastCapturedPng = bytes;
        _lastCapturedLogicalSize = capturedLogicalSize;
        _preferInAppCapture = true;
        final clipboard = SystemClipboard.instance;
        if (clipboard != null) {
          // Write to Android system clipboard asynchronously so the UI responds
          // instantly even while One UI indexes the clipboard image.
          final item = DataWriterItem()..add(Formats.png(bytes));
          unawaited(
            clipboard.write([item]).catchError((Object e) {
              log.warning('Clipboard write failed: $e');
            }),
          );
        }
        if (mounted) {
          ToastBubble.show(
            context,
            message: '已复制截图',
            icon: Icons.copy_rounded,
            duration: const Duration(milliseconds: 2400),
            actionLabel: '点选粘贴',
            onAction: () {
              if (!mounted) return;
              setState(() {
                _pendingPaste = (
                  bytes: bytes,
                  extension: '.png',
                  preferredSize: capturedLogicalSize,
                );
              });
            },
          );
        }
      } else if (action == RegionCaptureAction.save) {
        if (mounted) {
          await FileManager.exportFile(
            '${coreInfo.fileName}_crop_${DateTime.now().millisecondsSinceEpoch}.png',
            bytes,
            isImage: true,
            context: context,
          );
          if (mounted) {
            ToastBubble.show(
              context,
              message: '已保存到相册',
              icon: Icons.download_done_rounded,
            );
          }
        }
      } else if (action == RegionCaptureAction.share) {
        if (mounted) {
          await FileManager.exportFile(
            '${coreInfo.fileName}_crop_${DateTime.now().millisecondsSinceEpoch}.png',
            bytes,
            isImage: false,
            context: context,
          );
        }
      } else if (action == RegionCaptureAction.insert) {
        _lastCapturedPng = bytes;
        _lastCapturedLogicalSize = capturedLogicalSize;
        _preferInAppCapture = true;
        final target = _visibleCenterTarget();
        await _pickPhotos(
          [_PhotoInfo(bytes, '.png')],
          target.pageIndex,
          target.localCenter,
          capturedLogicalSize,
        );
        if (mounted) {
          ToastBubble.show(
            context,
            message: '已贴入第 ${target.pageIndex + 1} 页',
            icon: Icons.check_circle_outline,
          );
        }
      }
    } catch (e, st) {
      log.warning('Region capture failed: $e', e, st);
      if (mounted) {
        ToastBubble.show(
          context,
          message: '截图失败：$e',
          icon: Icons.error_outline,
          duration: const Duration(milliseconds: 2000),
        );
      }
    } finally {
      if (mounted) setState(() => _isCapturingRegion = false);
    }
  }

  void _appendNewPageAndScroll() {
    if (coreInfo.readOnly) return;
    final lastIndex = coreInfo.pages.length - 1;
    insertPageAfter(lastIndex);
    final targetIndex = lastIndex + 1;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final size = MediaQuery.sizeOf(context);
      CanvasGestureDetector.scrollToPage(
        pageIndex: targetIndex,
        pages: coreInfo.pages,
        screenWidth: size.width,
        screenHeight: size.height,
        axis: stows.editorScrollAxis.value,
        transformationController: _transformationController,
      );
    });
  }

  void _changeScrollAxis(Axis axis) {
    if (stows.editorScrollAxis.value == axis) return;
    final preservedPage = currentPageIndex;
    stows.editorScrollAxis.value = axis;
    CanvasGestureDetector.clearTransformCache(coreInfo.filePath);
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final size = MediaQuery.sizeOf(context);
      CanvasGestureDetector.scrollToPage(
        pageIndex: preservedPage,
        pages: coreInfo.pages,
        screenWidth: size.width,
        screenHeight: size.height,
        axis: axis,
        transformationController: _transformationController,
      );
    });
  }

  void _openOutlineSheet() {
    final size = MediaQuery.sizeOf(context);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: ColorScheme.of(context).surface,
      constraints: BoxConstraints(
        maxWidth: size.width >= 700 ? 520 : double.infinity,
      ),
      builder: (context) => OutlineSheet(
        outline: coreInfo.outline,
        currentPageIndex: currentPageIndex,
        totalPages: coreInfo.pages.length,
        hasPdfPages: _hasPdfPages,
        onJumpTo: (pageIndex, {double? yRatio}) =>
            jumpToPage(pageIndex, yRatio: yRatio),
        onAddUserBookmark: (title, pageIndex, colorValue) async {
          coreInfo.outline.add(
            NoteOutlineNode(
              id: NoteOutlineUtils.nextId('user'),
              title: title,
              targetPageIndex: pageIndex,
              source: NoteOutlineSource.user,
              colorValue: colorValue,
            ),
          );
          setState(() {});
          autosaveAfterDelay();
        },
        onRenameNode: (node, newTitle) {
          node.title = newTitle;
          setState(() {});
          autosaveAfterDelay();
        },
        onDeleteNode: (node) {
          NoteOutlineUtils.removeById(coreInfo.outline, node.id);
          setState(() {});
          autosaveAfterDelay();
        },
        onReloadPdfOutline: () => _backfillPdfOutlines(silent: false),
      ),
    );
  }

  void jumpToPage(
    int pageIndex, {
    double? yRatio,
    bool recordHistory = true,
  }) {
    if (!mounted || coreInfo.pages.isEmpty) return;
    final target = pageIndex.clamp(0, coreInfo.pages.length - 1);
    final current = currentPageIndex;
    if (recordHistory && target != current) {
      if (_jumpBackStack.isEmpty || _jumpBackStack.last.pageIndex != current) {
        _jumpBackStack.add(
          _JumpLocation(
            pageIndex: current,
            transform: _transformationController.value.clone(),
          ),
        );
        if (_jumpBackStack.length > 15) _jumpBackStack.removeAt(0);
      }
      _jumpBackHideTimer?.cancel();
      _showJumpBackPill = true;
      _jumpBackHideTimer = Timer(const Duration(seconds: 12), () {
        if (mounted) setState(() => _showJumpBackPill = false);
      });
    }

    final size = MediaQuery.sizeOf(context);
    CanvasGestureDetector.scrollToPage(
      pageIndex: target,
      pages: coreInfo.pages,
      screenWidth: size.width,
      screenHeight: size.height,
      axis: stows.editorScrollAxis.value,
      yRatio: yRatio,
      transformationController: _transformationController,
    );
    setState(() {});
  }

  void _jumpBackFromHistory() {
    if (_jumpBackStack.isEmpty) return;
    final previous = _jumpBackStack.removeLast();
    _transformationController.value = previous.transform;
    _jumpBackHideTimer?.cancel();
    setState(() {
      _showJumpBackPill = _jumpBackStack.isNotEmpty;
    });
  }

  Widget pageBuilder(BuildContext context, int pageIndex) {
    final page = coreInfo.pages[pageIndex];
    final currentStroke = Pen.currentStroke?.pageIndex == pageIndex
        ? Pen.currentStroke
        : null;
    return Canvas(
      path: coreInfo.filePath,
      page: page,
      pageIndex: pageIndex,
      textEditing: currentTool == Tool.textEditing,
      coreInfo: coreInfo,
      currentStroke: currentStroke,
      currentStrokeDetectedShape:
          currentTool is ShapePen && currentStroke != null
          ? ShapePen.detectedShape
          : null,
      currentSelection: () {
        if (currentTool is! Select) return null;
        final selectResult = (currentTool as Select).selectResult;
        if (selectResult.pageIndex != pageIndex) return null;
        return selectResult;
      }(),
      setAsBackground: (EditorImage image) {
        if (page.backgroundImage != null) {
          // restore previous background image as normal image
          page.images.add(page.backgroundImage!);
        }
        page.images.remove(image);
        page.backgroundImage = image;

        CanvasImage.activeListener
            .notifyListenersPlease(); // un-select active image

        autosaveAfterDelay();
        setState(() {});
      },
      currentTool: currentTool,
      currentScale: _transformationController.value.approxScale,
    );
  }

  Widget pageManager(BuildContext context) {
    return EditorPageManager(
      coreInfo: coreInfo,
      currentPageIndex: currentPageIndex,
      redrawAndSave: () => setState(() {
        if (coreInfo.readOnly) return;
        autosaveAfterDelay();
      }),
      insertPageAfter: insertPageAfter,
      duplicatePage: (int pageIndex) => setState(() {
        if (coreInfo.readOnly) return;
        final page = coreInfo.pages[pageIndex];
        final newPage = page.copyWith(
          strokes: page.strokes
              .map((stroke) => stroke.copy()..pageIndex += 1)
              .toList(),
          images: page.images
              .map((image) => image.copy()..pageIndex += 1)
              .toList(),
          quill: QuillStruct(
            controller: flutter_quill.QuillController(
              document: flutter_quill.Document.fromDelta(
                page.quill.controller.document.toDelta(),
              ),
              selection: const TextSelection.collapsed(offset: 0),
            ),
            focusNode: FocusNode(debugLabel: 'Quill Focus Node'),
          ),
          backgroundImage: page.backgroundImage?.copy()?..pageIndex += 1,
        );
        coreInfo.pages.insert(pageIndex + 1, newPage);
        NoteOutlineUtils.remapOnInsert(
          coreInfo.outline,
          insertIndex: pageIndex + 1,
          count: 1,
        );
        listenToQuillChanges(newPage.quill, pageIndex + 1);
        history.recordChange(
          HistoricPageInsert(pageIndex: pageIndex + 1, page: newPage),
        );
        autosaveAfterDelay();
      }),
      clearPage: clearPage,
      deletePage: (int pageIndex) => setState(() {
        if (coreInfo.readOnly) return;
        final page = coreInfo.pages.removeAt(pageIndex);
        NoteOutlineUtils.remapOnDelete(
          coreInfo.outline,
          deleteIndex: pageIndex,
          count: 1,
        );
        createPage(pageIndex - 1);
        history.recordChange(
          HistoricPageDelete(pageIndex: pageIndex, page: page),
        );
        autosaveAfterDelay();
      }),
      transformationController: _transformationController,
    );
  }

  void insertPageAfter(int pageIndex) => setState(() {
    if (coreInfo.readOnly) return;
    final page = EditorPage();
    coreInfo.pages.insert(pageIndex + 1, page);
    NoteOutlineUtils.remapOnInsert(
      coreInfo.outline,
      insertIndex: pageIndex + 1,
      count: 1,
    );
    listenToQuillChanges(page.quill, pageIndex + 1);
    history.recordChange(
      HistoricPageInsert(pageIndex: pageIndex + 1, page: page),
    );
    autosaveAfterDelay();
  });

  void clearPage(int pageIndex) {
    if (coreInfo.readOnly) return;
    final page = coreInfo.pages[pageIndex];
    setState(() {
      final removedStrokes = page.strokes.toList();
      final removedImages = page.images.toList();
      page.strokes.clear();
      page.images.clear();
      removeExcessPages();
      history.recordChange(
        HistoricDelete(strokes: removedStrokes, images: removedImages),
      );
      autosaveAfterDelay();
    });
  }

  void clearAllPages() {
    if (coreInfo.readOnly) return;
    setState(() {
      final removedStrokes = <Stroke>[];
      final removedImages = <EditorImage>[];
      for (final page in coreInfo.pages) {
        removedStrokes.addAll(page.strokes);
        removedImages.addAll(page.images);
        page.strokes.clear();
        page.images.clear();
      }
      removeExcessPages();
      history.recordChange(
        HistoricDelete(strokes: removedStrokes, images: removedImages),
      );
    });
    autosaveAfterDelay();
  }

  Future<void> showVersionTooNewDialog() async {
    final disableReadOnly =
        await showDialog(
          context: context,
          builder: (context) => AdaptiveAlertDialog(
            title: Text(t.editor.versionTooNew.title),
            content: Text(t.editor.versionTooNew.subtitle),
            actions: [
              CupertinoDialogAction(
                child: Text(t.common.cancel),
                onPressed: () => Navigator.pop(context, false),
              ),
              CupertinoDialogAction(
                child: Text(t.editor.versionTooNew.allowEditing),
                onPressed: () => Navigator.pop(context, true),
              ),
            ],
          ),
        ) ??
        false;

    if (!mounted) return;
    if (!disableReadOnly) return;

    if (coreInfo.readOnlyReason == .versionTooNew) {
      coreInfo.readOnlyReason = null;
      if (mounted) setState(() {});
    }
  }

  late int _lastCurrentPageIndex = coreInfo.initialPageIndex ?? 0;

  /// The index of the page that is currently centered on screen.
  int get currentPageIndex {
    if (!mounted) return _lastCurrentPageIndex;

    final size = MediaQuery.sizeOf(context);
    final axis = stows.editorScrollAxis.value;

    return _lastCurrentPageIndex = getPageIndexFromScrollPosition(
      scrollY: axis == Axis.vertical ? -scrollY : -scrollX,
      screenWidth: size.width,
      screenHeight: size.height,
      axis: axis,
      pages: coreInfo.pages,
    );
  }

  @visibleForTesting
  static int getPageIndexFromScrollPosition({
    required double scrollY,
    required double screenWidth,
    double? screenHeight,
    Axis axis = Axis.vertical,
    required List<EditorPage> pages,
  }) {
    for (int pageIndex = 0; pageIndex < pages.length; pageIndex++) {
      final bottomOfPage = CanvasGestureDetector.getTopOfPage(
        pageIndex: pageIndex + 1, // top/left of next page
        pages: pages,
        screenWidth: screenWidth,
        screenHeight: screenHeight,
        axis: axis,
      );

      if (scrollY < bottomOfPage) {
        return pageIndex;
      }
    }
    // below/beyond the last page
    return pages.length - 1;
  }

  @override
  void dispose() {
    if (Platform.isAndroid) {
      _jsPluginChannel.setMethodCallHandler(null);
    }
    if (PomodoroController.instance.onCompleted == _onPomodoroCompleted) {
      PomodoroController.instance.onCompleted = null;
    }
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_cleanUpAsync());

    DynamicMaterialApp.removeFullscreenListener(_setState);

    _delayedSaveTimer?.cancel();
    _watchServerTimer?.cancel();
    _lastSeenPointerCountTimer?.cancel();
    _jumpBackHideTimer?.cancel();
    _hoverIdleTimer?.cancel();
    _eraserCursor.dispose();
    _shapePreview.dispose();

    _removeKeybindings();

    // manually save pen properties since the listeners don't fire if a property is changed
    stows.lastFountainPenOptions.notifyListeners();
    stows.lastBallpointPenOptions.notifyListeners();
    stows.lastHighlighterOptions.notifyListeners();
    stows.lastPencilOptions.notifyListeners();
    stows.lastShapePenOptions.notifyListeners();

    super.dispose();
  }

  Future<void> _cleanUpAsync() async {
    try {
      if (_renameTimer?.isActive ?? false) {
        _renameTimer!.cancel();
        await _renameFileNow();
        filenameTextEditingController.dispose();
      }
      await saveToFile();
    } finally {
      coreInfo.dispose();
    }
  }
}

class _JumpLocation {
  const new({required this.pageIndex, required this.transform});

  final int pageIndex;
  final Matrix4 transform;
}
