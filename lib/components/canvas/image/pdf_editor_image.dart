part of 'editor_image.dart';

class PdfEditorImage extends EditorImage {
  Uint8List? pdfBytes;

  /// The index of the relevant page in the [_pdfDocument].
  /// The first page is 0.
  final int pdfPage;

  /// If the pdf needs to be loaded from disk, this is the File
  /// that the pdf will be loaded from.
  final File? pdfFile;

  final _pdfDocument = ValueNotifier<PdfDocument?>(null);
  final _pdfLinks = ValueNotifier<List<PdfLink>>(const []);

  static final log = Logger('PdfEditorImage');

  new({
    required super.id,
    required super.assetCache,
    required this.pdfBytes,
    required this.pdfFile,
    required this.pdfPage,
    required super.pageIndex,
    required super.pageSize,
    super.invertible,
    super.backgroundFit,
    required super.onMoveImage,
    required super.onDeleteImage,
    required super.onMiscChange,
    super.onLoad,
    super.newImage,
    super.dstRect,
    required super.naturalSize,
    super.isThumbnail,
  }) : assert(
         !naturalSize.isEmpty,
         'naturalSize must be set for PdfEditorImage',
       ),
       assert(
         pdfBytes != null || pdfFile != null,
         'pdfFile must be set if pdfBytes is null',
       ),
       super(extension: '.pdf', srcRect: .zero);

  factory fromJson(
    Map<String, dynamic> json, {
    required List<Uint8List>? inlineAssets,
    bool isThumbnail = false,
    required String sbnPath,
    required AssetCache assetCache,
  }) {
    final extension = json['e'] as String?;
    assert(extension == null || extension == '.pdf');

    final assetIndex = json['a'] as int?;
    final Uint8List? pdfBytes;
    File? pdfFile;
    if (assetIndex != null) {
      if (inlineAssets == null) {
        pdfFile = FileManager.getFile(
          '$sbnPath${Editor.extension}.$assetIndex',
        );
        pdfBytes = assetCache.get(pdfFile);
      } else {
        pdfBytes = inlineAssets[assetIndex];
      }
    } else {
      if (kDebugMode) {
        throw Exception('PdfEditorImage.fromJson: pdf bytes not found');
      }
      pdfBytes = Uint8List(0);
    }

    int? pdfPage = json['pdfi'];
    if (pdfPage == null) {
      log.warning(
        'fromJson: missing pdfPage. '
        'This may have been caused by https://github.com/saber-notes/saber/issues/1689.',
      );
      pdfPage = 0;
    }

    return PdfEditorImage(
      id:
          json['id'] ??
          -1, // -1 will be replaced by EditorCoreInfo._handleEmptyImageIds()
      assetCache: assetCache,
      pdfBytes: pdfBytes,
      pdfFile: pdfFile,
      pdfPage: pdfPage,
      pageIndex: json['i'] ?? 0,
      pageSize: .infinite,
      invertible: json['v'] ?? true,
      backgroundFit: json['f'] != null ? .values[json['f']] : .contain,
      onMoveImage: null,
      onDeleteImage: null,
      onMiscChange: null,
      onLoad: null,
      newImage: false,
      dstRect: .fromLTWH(
        json['x'] ?? 0,
        json['y'] ?? 0,
        json['w'] ?? 0,
        json['h'] ?? 0,
      ),
      naturalSize: Size(json['nw'] ?? 0, json['nh'] ?? 0),
      isThumbnail: isThumbnail,
    );
  }

  @override
  Map<String, dynamic> toJson(OrderedAssetCache assets) {
    final json = super.toJson(assets);
    assert(!json.containsKey('a'));

    json['a'] = pdfFile != null
        ? assets.addFile(pdfFile!)
        : assets.addBytes(pdfBytes!);
    json['pdfi'] = pdfPage;

    return json;
  }

  @override
  Future<void> firstLoad() async {
    assert(srcRect.isEmpty);
    assert(!naturalSize.isEmpty);

    if (dstRect.isEmpty) {
      final dstSize = pageSize != null
          ? EditorImage.resize(naturalSize, pageSize!)
          : naturalSize;
      dstRect = dstRect.topLeft & dstSize;
    }

    assert(id != -1, 'id must be set before firstLoad is called');
    _pdfDocument.value ??= await assetCache.pdfDocumentCache.load(
      pdfFile?.path ?? 'inline_pdf_$id.pdf',
      pdfBytes: pdfBytes,
    );
    await _pdfDocument.value!.pages[pdfPage].ensureLoaded();
    if (!isThumbnail) {
      unawaited(_loadLinksSafely());
    }
  }

  Future<List<PdfLink>> ensureLinksLoaded() async {
    if (_pdfLinks.value.isNotEmpty) return _pdfLinks.value;
    await _loadLinksSafely();
    return _pdfLinks.value;
  }

  /// Hit-tests a page-local point ([localPos] inside [renderedPageSize]) against
  /// loaded PDF link annotations, accounting for [backgroundFit] and PDF's
  /// bottom-left Y-up coordinate system.
  PdfLink? hitTestLink(Offset localPos, Size renderedPageSize) {
    final doc = _pdfDocument.value;
    final links = _pdfLinks.value;
    if (doc == null || links.isEmpty) return null;
    if (pdfPage < 0 || pdfPage >= doc.pages.length) return null;

    final pageObj = doc.pages[pdfPage];
    final pageW = pageObj.width;
    final pageH = pageObj.height;
    if (pageW <= 0 || pageH <= 0) return null;

    // Match the BoxFit used when rendering PdfPageView inside the EditorPage.
    final fitted = applyBoxFit(backgroundFit, Size(pageW, pageH), renderedPageSize);
    final dstSize = fitted.destination;
    final dstOffset = Offset(
      (renderedPageSize.width - dstSize.width) / 2,
      (renderedPageSize.height - dstSize.height) / 2,
    );
    final dstRect = dstOffset & dstSize;
    if (!dstRect.contains(localPos)) return null;

    final nx = (localPos.dx - dstRect.left) / dstRect.width;
    final ny = (localPos.dy - dstRect.top) / dstRect.height;

    final pdfX = nx * pageW;
    final pdfY = (1.0 - ny) * pageH;

    for (final link in links) {
      if (link.dest?.pageNumber == null || link.dest!.pageNumber < 1) continue;
      for (final r in link.rects) {
        final left = min(r.left, r.right);
        final right = max(r.left, r.right);
        final bottom = min(r.bottom, r.top);
        final top = max(r.bottom, r.top);
        if (pdfX >= left && pdfX <= right && pdfY >= bottom && pdfY <= top) {
          return link;
        }
      }
    }
    return null;
  }

  Future<void> _loadLinksSafely() async {
    final doc = _pdfDocument.value;
    if (doc == null) return;
    if (pdfPage < 0 || pdfPage >= doc.pages.length) return;
    try {
      final links = await doc.pages[pdfPage].loadLinks(
        compact: false,
        enableAutoLinkDetection: false,
      );
      debugPrint(
        'PDFLINK_DEBUG load pdfPage=$pdfPage count=${links.length} '
        'first=${links.isNotEmpty ? links.first.toString() : "none"}',
      );
      if (links.isNotEmpty) {
        _pdfLinks.value = links;
      }
    } catch (e) {
      debugPrint('PDFLINK_DEBUG load_err pdfPage=$pdfPage err=$e');
      log.fine('Failed to load PDF links on page $pdfPage: $e');
    }
  }

  @override
  Future<void> loadIn() async => await super.loadIn();

  @override
  Future<bool> loadOut() async => await super.loadOut();

  @override
  Future<void> precache(BuildContext context) async {
    if (_pdfDocument.value != null) return;

    final completer = Completer<void>();

    void onDocumentSet() {
      if (_pdfDocument.value == null) return;
      if (completer.isCompleted) return;
      completer.complete();
      _pdfDocument.removeListener(onDocumentSet);
    }

    _pdfDocument.addListener(onDocumentSet);
    return completer.future;
  }

  @override
  Widget buildImageWidget({
    required BuildContext context,
    required BoxFit? overrideBoxFit,
    required bool isBackground,
    required bool invert,
  }) {
    return ValueListenableBuilder(
      valueListenable: _pdfDocument,
      builder: (context, pdfDocument, child) {
        if (pdfDocument == null) {
          return SizedBox.fromSize(size: srcRect.size);
        }
        return InvertWidget(
          invert: invert,
          child: PdfPageView(
            document: pdfDocument,
            // [PdfPageView.pageNumber] starts at 1 not 0
            pageNumber: pdfPage + 1,
            decoration: const BoxDecoration(),
          ),
        );
      },
    );
  }

  @override
  PdfEditorImage copy() => PdfEditorImage(
    id: id,
    assetCache: assetCache,
    pdfBytes: pdfBytes,
    pdfPage: pdfPage,
    pdfFile: pdfFile,
    pageIndex: pageIndex,
    pageSize: .infinite,
    invertible: invertible,
    backgroundFit: backgroundFit,
    onMoveImage: onMoveImage,
    onDeleteImage: onDeleteImage,
    onMiscChange: onMiscChange,
    onLoad: onLoad,
    newImage: true,
    dstRect: dstRect,
    naturalSize: naturalSize,
    isThumbnail: isThumbnail,
  );

  @override
  void dispose() {
    pdfBytes = null;
    _pdfDocument.dispose();
    _pdfLinks.dispose();
    super.dispose();
  }
}
