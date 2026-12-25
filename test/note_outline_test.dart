import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/editor/note_outline.dart';

void main() {
  group('NoteOutlineNode JSON', () {
    test('round-trips nested nodes and optional fields', () {
      final original = NoteOutlineNode(
        id: 'n1',
        title: '第一章 绪论',
        targetPageIndex: 3,
        targetYRatio: 0.25,
        source: NoteOutlineSource.pdf,
        pdfSourceKey: 'book.pdf',
        pdfOriginalPage: 4,
        children: [
          NoteOutlineNode(
            id: 'n1_1',
            title: '1.1 背景',
            targetPageIndex: 5,
            source: NoteOutlineSource.user,
            colorValue: 0xFFF59E0B,
          ),
        ],
      );

      final restored = NoteOutlineNode.fromJson(original.toJson());
      expect(restored.id, 'n1');
      expect(restored.title, '第一章 绪论');
      expect(restored.targetPageIndex, 3);
      expect(restored.targetYRatio, 0.25);
      expect(restored.source, NoteOutlineSource.pdf);
      expect(restored.pdfSourceKey, 'book.pdf');
      expect(restored.pdfOriginalPage, 4);
      expect(restored.children, hasLength(1));
      expect(restored.children.first.source, NoteOutlineSource.user);
      expect(restored.children.first.colorValue, 0xFFF59E0B);
    });

    test('handles missing/invalid optional json safely', () {
      expect(NoteOutlineUtils.listFromJson(null), isEmpty);
      expect(NoteOutlineUtils.listFromJson('invalid'), isEmpty);
      final parsed = NoteOutlineNode.fromJson({'t': '旧节点'});
      expect(parsed.title, '旧节点');
      expect(parsed.targetPageIndex, isNull);
      expect(parsed.isMissing, isFalse);
      expect(parsed.children, isEmpty);
    });
  });

  group('NoteOutlineUtils.fromPdfOutline', () {
    test('converts nested PDF outline with page offset and clamps', () {
      const pdfNodes = <PdfOutlineNode>[
        PdfOutlineNode(
          title: 'Chapter 1',
          dest: PdfDest(1, PdfDestCommand.fit, null),
          children: [
            PdfOutlineNode(
              title: 'Section 1.2',
              dest: PdfDest(99, PdfDestCommand.fit, null),
              children: [],
            ),
          ],
        ),
      ];

      final out = NoteOutlineUtils.fromPdfOutline(
        pdfNodes,
        pageOffset: 2,
        pdfPageCount: 10,
        totalPageCount: 13,
        pdfSourceKey: 'math.pdf',
      );
      expect(out, hasLength(1));
      expect(out.first.targetPageIndex, 2);
      expect(out.first.pdfOriginalPage, 1);
      // 99 clamped to last page of PDF (index 9) + offset 2 = 11
      expect(out.first.children.first.targetPageIndex, 11);
    });

    test('wraps second PDF import in group node without overwriting', () {
      const pdfNodes = <PdfOutlineNode>[
        PdfOutlineNode(
          title: 'Intro',
          dest: PdfDest(1, PdfDestCommand.fit, null),
          children: [],
        ),
      ];
      final wrapped = NoteOutlineUtils.fromPdfOutline(
        pdfNodes,
        pageOffset: 20,
        pdfPageCount: 5,
        totalPageCount: 26,
        pdfSourceKey: 'part2.pdf',
        wrapInGroupTitle: 'part2.pdf',
      );
      expect(wrapped, hasLength(1));
      expect(wrapped.first.title, 'part2.pdf');
      expect(wrapped.first.targetPageIndex, 20);
      expect(wrapped.first.children.first.targetPageIndex, 20);
    });
  });

  group('NoteOutlineUtils page remapping', () {
    List<NoteOutlineNode> sampleTree() => [
      NoteOutlineNode(
        id: 'a',
        title: 'A',
        targetPageIndex: 2,
        children: [NoteOutlineNode(id: 'b', title: 'B', targetPageIndex: 5)],
      ),
      NoteOutlineNode(id: 'c', title: 'C', targetPageIndex: 8),
    ];

    test('remapOnInsert shifts nodes at or after insertIndex', () {
      final tree = sampleTree();
      NoteOutlineUtils.remapOnInsert(tree, insertIndex: 5, count: 2);
      expect(tree[0].targetPageIndex, 2);
      expect(tree[0].children[0].targetPageIndex, 7);
      expect(tree[1].targetPageIndex, 10);
    });

    test('remapOnDelete marks deleted targets missing and shifts later ones', () {
      final tree = sampleTree();
      NoteOutlineUtils.remapOnDelete(tree, deleteIndex: 5, count: 1);
      expect(tree[0].targetPageIndex, 2);
      expect(tree[0].children[0].isMissing, isTrue);
      expect(tree[0].children[0].targetPageIndex, isNull);
      expect(tree[1].targetPageIndex, 7);
    });

    test('remapOnReorder updates moved and shifted indices accurately', () {
      final tree = sampleTree();
      NoteOutlineUtils.remapOnReorder(tree, oldIndex: 2, newIndex: 7);
      expect(tree[0].targetPageIndex, 7);
      expect(tree[0].children[0].targetPageIndex, 4);
      expect(tree[1].targetPageIndex, 8);
    });
  });

  group('NoteOutlineUtils.filter', () {
    test('supports case-insensitive English and Chinese substring search', () {
      final tree = [
        NoteOutlineNode(
          id: '1',
          title: 'Calculus Basics',
          targetPageIndex: 0,
          children: [
            NoteOutlineNode(id: '2', title: '微积分极限', targetPageIndex: 2),
          ],
        ),
        NoteOutlineNode(id: '3', title: 'Linear Algebra', targetPageIndex: 10),
      ];

      final en = NoteOutlineUtils.filter(tree, 'algebra');
      expect(en, hasLength(1));
      expect(en.first.id, '3');

      final zh = NoteOutlineUtils.filter(tree, '极限');
      expect(zh, hasLength(1));
      expect(zh.first.id, '1');
      expect(zh.first.children.single.id, '2');
    });
  });
}
