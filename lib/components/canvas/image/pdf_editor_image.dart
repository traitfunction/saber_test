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

  Future<void> _loadLinksSafely() async {
    final doc = _pdfDocument.value;
    if (doc == null) return;
    if (pdfPage < 0 || pdfPage >= doc.pages.length) return;
    try {
      final links = await doc.pages[pdfPage].loadLinks();
      if (links.isNotEmpty) {
        _pdfLinks.value = links;
      }
    } catch (e) {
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
          child: Stack(
            fit: StackFit.expand,
            children: [
              PdfPageView(
                document: pdfDocument,
                // [PdfPageView.pageNumber] starts at 1 not 0
                pageNumber: pdfPage + 1,
                decoration: const BoxDecoration(),
              ),
              if (!isThumbnail)
                ValueListenableBuilder<List<PdfLink>>(
                  valueListenable: _pdfLinks,
                  builder: (context, links, _) {
                    if (links.isEmpty) return const SizedBox.shrink();
                    final pageObj = pdfDocument.pages[pdfPage];
                    final pageW = pageObj.width;
                    final pageH = pageObj.height;
                    if (pageW <= 0 || pageH <= 0) {
                      return const SizedBox.shrink();
                    }
                    final sourceKey =
                        pdfFile?.path ?? 'inline_pdf_$id.pdf';
                    return LayoutBuilder(
                      builder: (context, constraints) {
                        final w = constraints.maxWidth;
                        final h = constraints.maxHeight;
                        if (!w.isFinite || !h.isFinite || w <= 0 || h <= 0) {
                          return const SizedBox.shrink();
                        }
                        final children = <Widget>[];
                        for (final link in links) {
                          final destPage = link.dest?.pageNumber;
                          if (destPage == null || destPage < 1) continue;
                          for (final r in link.rects) {
                            // PDF coordinates have origin at bottom-left (Y up);
                            // Flutter has origin at top-left (Y down).
                            final left = (r.left / pageW) * w;
                            final width = ((r.right - r.left).abs() / pageW) * w;
                            final top = ((pageH - r.top) / pageH) * h;
                            final height = ((r.top - r.bottom).abs() / pageH) * h;
                            if (width <= 1 || height <= 1) continue;
                            children.add(
                              Positioned(
                                left: left,
                                top: top,
                                width: width,
                                height: height,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onTap: () {
                                    PdfLinkJumpNotification(
                                      targetPdfPageNumber: destPage,
                                      pdfSourceKey: sourceKey,
                                      sourcePageIndex: pageIndex,
                                    ).dispatch(context);
                                  },
                                  child: const SizedBox.expand(),
                                ),
                              ),
                            );
                          }
                        }
                        return Stack(children: children);
                      },
                    );
                  },
                ),
            ],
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
