import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/editor/pdf_internal_link_parser.dart';

Uint8List _bytes(String s) => Uint8List.fromList(latin1.encode(s));

void main() {
  group('parsePdfInternalLinks', () {
    test('resolves PDF 1.1 catalog /Dests dict with /Dest /name and /XYZ yRatio', () {
      const pdf = '''
%PDF-1.4
1 0 obj
<</Type/Catalog/Pages 2 0 R/Dests 3 0 R>>
endobj
2 0 obj
<</Type/Pages/Count 2/MediaBox[0 0 600 800]/Kids[4 0 R 5 0 R]>>
endobj
3 0 obj
<</part-lec[5 0 R/XYZ 0 600 0]/lec-#25E7#25BB[5 0 R/XYZ 0 200 0]>>
endobj
4 0 obj
<</Type/Page/Parent 2 0 R/Annots[6 0 R 7 0 R]>>
endobj
5 0 obj
<</Type/Page/Parent 2 0 R>>
endobj
6 0 obj
<</Type/Annot/Subtype/Link/Rect[50 700 500 740]/Dest/part-lec>>
endobj
7 0 obj
<</Type/Annot/Subtype/Link/Rect[50 640 500 680]/Dest/lec-#25E7#25BB>>
endobj
''';
      final links = parsePdfInternalLinks(_bytes(pdf));
      expect(links.keys, [0]);
      expect(links[0], hasLength(2));

      final first = links[0]![0];
      expect(first.targetPageIndex, 1);
      expect(first.targetYRatio, closeTo(0.25, 1e-6));
      expect(first.containsPdfPoint(100, 720), isTrue);
      expect(first.containsPdfPoint(100, 600), isFalse);

      final second = links[0]![1];
      expect(second.targetPageIndex, 1);
      expect(second.targetYRatio, closeTo(0.75, 1e-6));
    });

    test('resolves PDF 1.2+ /Names -> /Dests name tree with /Kids and /A /GoTo', () {
      const pdf = '''
%PDF-1.5
1 0 obj
<</Type/Catalog/Pages 2 0 R/Names 3 0 R>>
endobj
2 0 obj
<</Type/Pages/Count 3/Kids[4 0 R 5 0 R 6 0 R]>>
endobj
3 0 obj
<</Dests 7 0 R>>
endobj
7 0 obj
<</Kids[8 0 R]>>
endobj
8 0 obj
<</Names[(sec-a)[5 0 R/XYZ 0 500 0](sec-b)<</D[6 0 R/XYZ 0 100 0]>>]>>
endobj
4 0 obj
<</Type/Page/Parent 2 0 R/MediaBox[0 0 500 1000]/Annots 9 0 R>>
endobj
5 0 obj
<</Type/Page/Parent 2 0 R/MediaBox[0 0 500 1000]>>
endobj
6 0 obj
<</Type/Page/Parent 2 0 R/MediaBox[0 0 500 1000]>>
endobj
9 0 obj
[10 0 R 11 0 R 12 0 R]
endobj
10 0 obj
<</Type/Annot/Subtype/Link/Rect[10 10 100 40]/A<</S/GoTo/D(sec-a)>>>>
endobj
11 0 obj
<</Type/Annot/Subtype/Link/Rect[10 50 100 80]/Dest(sec-b)>>
endobj
12 0 obj
<</Type/Annot/Subtype/Link/Rect[10 90 100 120]/Dest[6 0 R/Fit]>>
endobj
''';
      final links = parsePdfInternalLinks(_bytes(pdf));
      expect(links[0], hasLength(3));
      expect(links[0]![0].targetPageIndex, 1);
      expect(links[0]![0].targetYRatio, closeTo(0.5, 1e-6));
      expect(links[0]![1].targetPageIndex, 2);
      expect(links[0]![1].targetYRatio, closeTo(0.9, 1e-6));
      expect(links[0]![2].targetPageIndex, 2);
      expect(links[0]![2].targetYRatio, isNull);
    });

    test('honors incremental updates where later objects override earlier ones', () {
      const pdf = '''
%PDF-1.4
1 0 obj
<</Type/Catalog/Pages 2 0 R>>
endobj
2 0 obj
<</Type/Pages/Count 2/MediaBox[0 0 400 800]/Kids[3 0 R 4 0 R]>>
endobj
3 0 obj
<</Type/Page/Parent 2 0 R>>
endobj
4 0 obj
<</Type/Page/Parent 2 0 R>>
endobj
1 0 obj
<</Type/Catalog/Pages 2 0 R/Dests 5 0 R>>
endobj
3 0 obj
<</Type/Page/Parent 2 0 R/Annots[6 0 R]>>
endobj
5 0 obj
<</go4[4 0 R/XYZ 0 400 0]>>
endobj
6 0 obj
<</Type/Annot/Subtype/Link/Rect[0 0 200 100]/Dest/go4>>
endobj
''';
      final links = parsePdfInternalLinks(_bytes(pdf));
      expect(links[0], hasLength(1));
      expect(links[0]![0].targetPageIndex, 1);
      expect(links[0]![0].targetYRatio, closeTo(0.5, 1e-6));
    });
  });
}
