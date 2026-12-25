import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/canvas/page_layout_calculator.dart';

void main() {
  const viewport = Size(800, 1200);
  const pages = <Size>[
    Size(1000, 1400),
    Size(1400, 1000), // mixed landscape aspect ratio
    Size(1000, 1400),
  ];

  group('PageLayoutCalculator vertical', () {
    test('computes cumulative offsets for mixed aspect ratios', () {
      final p0 = PageLayoutCalculator.getOffsetOfPage(
        pageIndex: 0,
        pageSizes: pages,
        viewportSize: viewport,
        axis: Axis.vertical,
      );
      final p1 = PageLayoutCalculator.getOffsetOfPage(
        pageIndex: 1,
        pageSizes: pages,
        viewportSize: viewport,
        axis: Axis.vertical,
      );
      expect(p0, 0);
      // 800 * (1400/1000) + 16 = 1136
      expect(p1, closeTo(1136, 0.01));
    });

    test('getPageIndexFromOffset locates pages and between-page gaps', () {
      final idx0 = PageLayoutCalculator.getPageIndexFromOffset(
        scrollOffset: 500,
        pageSizes: pages,
        viewportSize: viewport,
        axis: Axis.vertical,
      );
      final idx1 = PageLayoutCalculator.getPageIndexFromOffset(
        scrollOffset: 1200,
        pageSizes: pages,
        viewportSize: viewport,
        axis: Axis.vertical,
      );
      expect(idx0, 0);
      expect(idx1, 1);
    });
  });

  group('PageLayoutCalculator horizontal', () {
    test('fits pages by height and lays out left-to-right', () {
      const landscapeViewport = Size(1280, 800);
      final p1 = PageLayoutCalculator.getOffsetOfPage(
        pageIndex: 1,
        pageSizes: pages,
        viewportSize: landscapeViewport,
        axis: Axis.horizontal,
      );
      // page 0 height fitted to 800 => width = 1000 * 800 / 1400 = 571.43, + 16 gap
      expect(p1, closeTo(587.43, 0.1));
      expect(
        PageLayoutCalculator.getPageIndexFromOffset(
          scrollOffset: 650,
          pageSizes: pages,
          viewportSize: landscapeViewport,
          axis: Axis.horizontal,
        ),
        1,
      );
    });

    test('soft snap leaves midpoint free and snaps only close to boundary', () {
      const landscapeViewport = Size(1280, 800);
      final p1 = PageLayoutCalculator.getOffsetOfPage(
        pageIndex: 1,
        pageSizes: pages,
        viewportSize: landscapeViewport,
        axis: Axis.horizontal,
      );
      // Far from boundary (parked halfway between page 0 and page 1) -> null
      expect(
        PageLayoutCalculator.computeSoftSnapOffset(
          currentOffset: p1 * 0.5,
          pageSizes: pages,
          viewportSize: landscapeViewport,
          axis: Axis.horizontal,
        ),
        isNull,
      );
      // Near boundary -> snaps gently
      expect(
        PageLayoutCalculator.computeSoftSnapOffset(
          currentOffset: p1 + 20,
          pageSizes: pages,
          viewportSize: landscapeViewport,
          axis: Axis.horizontal,
        ),
        closeTo(p1, 0.01),
      );
    });
  });
}
