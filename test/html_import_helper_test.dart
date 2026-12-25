import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/editor/html_import_helper.dart';

void main() {
  group('HtmlImportHelper CSS', () {
    test('generates margin preset and formula break protection CSS', () {
      const options = HtmlImportOptions(
        marginPreset: HtmlMarginPreset.noteColumn,
        fontScale: 1.15,
        avoidFormulaBreak: true,
      );
      final css = HtmlImportHelper.buildPrintCss(options);
      expect(css, contains('12mm 52mm 12mm 12mm'));
      expect(css, contains('115.0%'));
      expect(css, contains('mjx-container'));
      expect(css, contains('break-inside: avoid'));
    });

    test('injects style before closing head tag', () {
      const html = '<html><head><title>数值分析</title></head><body>Hi</body></html>';
      final out = HtmlImportHelper.injectPrintCss(html, '@page { margin: 10mm; }');
      expect(out, contains('<style id="saber-print-style">'));
      expect(out.indexOf('saber-print-style'), lessThan(out.indexOf('</head>')));
    });
  });

  group('HtmlImportHelper headings', () {
    test('normalizes dirty JS headings safely', () {
      final cleaned = HtmlImportHelper.normalizeHeadings([
        {'level': 1, 'title': '  第一章 插值法 ', 'offsetRatio': 0.1},
        {'level': 9, 'title': '子节', 'offsetRatio': 1.5},
        {'level': 2, 'title': '   ', 'offsetRatio': 0.3},
        'invalid',
      ]);
      expect(cleaned, hasLength(2));
      expect(cleaned[0].title, '第一章 插值法');
      expect(cleaned[1].level, 3);
      expect(cleaned[1].offsetRatio, 1.0);
    });

    test('builds nested outline tree mapped to PDF pages', () {
      final headings = const [
        HtmlHeading(level: 1, title: '第一章', offsetRatio: 0.0),
        HtmlHeading(level: 2, title: '1.1 拉格朗日插值', offsetRatio: 0.25),
        HtmlHeading(level: 3, title: '例题 1', offsetRatio: 0.5),
        HtmlHeading(level: 1, title: '第二章', offsetRatio: 0.75),
      ];
      final nodes = HtmlImportHelper.headingsToOutlineNodes(
        headings,
        pageOffset: 2,
        pdfPageCount: 9,
        totalPageCount: 12,
        pdfSourceKey: 'na.html',
      );
      expect(nodes, hasLength(2));
      expect(nodes[0].targetPageIndex, 2);
      expect(nodes[0].children, hasLength(1));
      expect(nodes[0].children.first.targetPageIndex, 4);
      expect(nodes[0].children.first.children.single.targetPageIndex, 6);
      expect(nodes[1].targetPageIndex, 8);
    });
  });
}
