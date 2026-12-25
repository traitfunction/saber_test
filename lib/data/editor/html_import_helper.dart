import 'package:saber/data/editor/note_outline.dart';

enum HtmlMarginPreset {
  compact('紧凑', '10mm'),
  normal('标准', '15mm'),
  wide('宽边距', '20mm'),
  noteColumn('右侧笔记栏', '12mm 52mm 12mm 12mm');

  const new(this.label, this.pageMargin);

  final String label;
  final String pageMargin;

  String get marginCss => '@page { margin: $pageMargin; }';
}

class HtmlImportOptions {
  const new({
    this.marginPreset = HtmlMarginPreset.normal,
    this.fontScale = 1.0,
    this.avoidFormulaBreak = true,
  });

  final HtmlMarginPreset marginPreset;
  final double fontScale;
  final bool avoidFormulaBreak;
}

class HtmlHeading {
  const new({
    required this.level,
    required this.title,
    required this.offsetRatio,
  });

  final int level;
  final String title;
  final double offsetRatio;
}

abstract final class HtmlImportHelper {
  static String buildPrintCss(HtmlImportOptions options) {
    final avoidBreakCss = options.avoidFormulaBreak
        ? '''
  .katex-display, .MathJax, mjx-container, pre, table, blockquote, img, figure, .example, .theorem, .proof, .problem, .solution {
    break-inside: avoid !important;
    page-break-inside: avoid !important;
  }'''
        : '';

    return '''
@font-face {
  font-family: "SaberMath";
  src: url("file:///android_asset/fonts/NotoSansMath-Regular.ttf") format("truetype");
  font-weight: 400;
  font-style: normal;
  font-display: block;
}

@page {
  margin: ${options.marginPreset.pageMargin};
}

math, math * {
  font-family: "SaberMath", "Noto Sans Math", "STIX Two Math", "Cambria Math", math !important;
}

@media print {
  html, body {
    font-size: ${(options.fontScale * 100).toStringAsFixed(1)}% !important;
    -webkit-print-color-adjust: exact !important;
    print-color-adjust: exact !important;
  }
  h1, h2, h3, h4 {
    break-after: avoid !important;
    page-break-after: avoid !important;
  }
  .task, .step, .zone, .notice, .danger {
    break-inside: avoid !important;
    page-break-inside: avoid !important;
  }$avoidBreakCss
}
''';
  }

  /// Injects [css] into an HTML document right before `</head>` if present,
  /// otherwise prepends it.
  static String injectPrintCss(String html, String css) {
    final styleTag = '<style id="saber-print-style">$css</style>';
    final headClose = RegExp(r'</head\s*>', caseSensitive: false);
    if (headClose.hasMatch(html)) {
      return html.replaceFirst(headClose, '$styleTag</head>');
    }
    return '$styleTag\n$html';
  }

  /// Returns JS that waits for fonts and MathJax/KaTeX rendering (up to 4.5s),
  /// extracts `h1~h3` headings, and notifies `window.SaberHtmlBridge.onReady(...)`.
  static String buildHeadingBridgeJs() {
    return r'''
(function() {
  if (window.__saberBridgeStarted) return;
  window.__saberBridgeStarted = true;
  var finished = false;
  function emit() {
    if (finished) return;
    finished = true;
    try {
      var scrollHeight = Math.max(1, document.documentElement.scrollHeight || document.body.scrollHeight || 1);
      var nodes = Array.from(document.querySelectorAll('h1, h2, h3')).map(function(el) {
        var rect = el.getBoundingClientRect();
        var top = rect.top + (window.scrollY || window.pageYOffset || 0);
        return {
          level: parseInt(el.tagName.substring(1), 10) || 1,
          title: (el.innerText || el.textContent || '').trim(),
          offsetRatio: Math.max(0, Math.min(1, top / scrollHeight))
        };
      }).filter(function(h) { return h.title.length > 0; });
      window.SaberHtmlBridge.onReady(JSON.stringify(nodes));
    } catch (e) {
      window.SaberHtmlBridge.onReady('[]');
    }
  }
  var timer = setTimeout(emit, 4500);
  var waits = [];
  if (document.fonts && document.fonts.load) {
    waits.push(document.fonts.load('16px SaberMath').catch(function() {}));
  }
  if (document.fonts && document.fonts.ready) {
    waits.push(document.fonts.ready.catch(function() {}));
  }
  if (window.MathJax && MathJax.startup && MathJax.startup.promise) {
    waits.push(MathJax.startup.promise.catch(function() {}));
  }
  Promise.all(waits).then(function() {
    // Allow one extra layout tick after MathJax finishes typesetting.
    setTimeout(function() {
      clearTimeout(timer);
      emit();
    }, 250);
  }).catch(function() {
    clearTimeout(timer);
    emit();
  });
})();
''';
  }

  /// Safely cleans a decoded JSON heading list returned from the WebView bridge.
  static List<HtmlHeading> normalizeHeadings(Object? raw) {
    if (raw is! List) return const [];
    final result = <HtmlHeading>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final title = item['title']?.toString().trim() ?? '';
      if (title.isEmpty) continue;
      final level = (_toDouble(item['level'])?.round() ?? 1).clamp(1, 3);
      final ratio = (_toDouble(item['offsetRatio']) ?? 0.0).clamp(0.0, 1.0);
      result.add(HtmlHeading(level: level, title: title, offsetRatio: ratio));
    }
    return result;
  }

  /// Converts a flat list of `h1~h3` [HtmlHeading]s into a nested
  /// [NoteOutlineNode] tree mapped onto `[pageOffset, pageOffset + pdfPageCount)`.
  static List<NoteOutlineNode> headingsToOutlineNodes(
    List<HtmlHeading> headings, {
    required int pageOffset,
    required int pdfPageCount,
    required int totalPageCount,
    required String pdfSourceKey,
    String? wrapInGroupTitle,
  }) {
    if (headings.isEmpty) return <NoteOutlineNode>[];

    final roots = <NoteOutlineNode>[];
    final stack = <(int level, NoteOutlineNode node)>[];

    for (int i = 0; i < headings.length; i++) {
      final h = headings[i];
      final localIdx = pdfPageCount > 1
          ? (h.offsetRatio * (pdfPageCount - 1)).round().clamp(
              0,
              pdfPageCount - 1,
            )
          : 0;
      final mapped = totalPageCount > 0
          ? (pageOffset + localIdx).clamp(0, totalPageCount - 1)
          : pageOffset + localIdx;

      final node = NoteOutlineNode(
        id: 'html_${pdfSourceKey}_$i',
        title: h.title,
        targetPageIndex: mapped,
        source: NoteOutlineSource.pdf,
        pdfSourceKey: pdfSourceKey,
        pdfOriginalPage: localIdx + 1,
      );

      while (stack.isNotEmpty && stack.last.$1 >= h.level) {
        stack.removeLast();
      }
      if (stack.isEmpty) {
        roots.add(node);
      } else {
        stack.last.$2.children.add(node);
      }
      stack.add((h.level, node));
    }

    if (wrapInGroupTitle != null && wrapInGroupTitle.trim().isNotEmpty) {
      final firstPage = totalPageCount > 0
          ? pageOffset.clamp(0, totalPageCount - 1)
          : pageOffset;
      return <NoteOutlineNode>[
        NoteOutlineNode(
          id: 'html_group_${pdfSourceKey}_${DateTime.now().microsecondsSinceEpoch}',
          title: wrapInGroupTitle.trim(),
          targetPageIndex: firstPage,
          source: NoteOutlineSource.pdf,
          pdfSourceKey: pdfSourceKey,
          pdfOriginalPage: 1,
          children: roots,
        ),
      ];
    }

    return roots;
  }

  static double? _toDouble(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }
}
