import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/tools/eraser.dart';
import 'package:sbn/has_size.dart';
import 'package:sbn/tool_id.dart';

Stroke makeLine(double startX, double endX) {
  final stroke = Stroke(
    color: Colors.black,
    pressureEnabled: false,
    options: StrokeOptions(size: 5),
    pageIndex: 0,
    page: HasSize(const Size(1000, 1400)),
    toolId: ToolId.ballpointPen,
  );
  stroke.addPoints([
    for (var i = 0; i <= 20; i++)
      Offset(startX + (endX - startX) * i / 20, 100),
  ]);
  return stroke;
}

void main() {
  test('擦过直线中间时拆分为两条左右子 stroke', () {
    final eraser = Eraser(size: 20);
    final original = makeLine(0, 200);
    final result = eraser.splitStrokesPartially(
      const Offset(100, 100),
      [original],
    );

    expect(result.removed, contains(original));
    expect(result.added.length, 2);
    for (final part in result.added) {
      expect(part.rawPoints.length, greaterThanOrEqualTo(1));
    }
  });

  test('擦过直线左侧端点时返回一条右侧剩余 stroke', () {
    final eraser = Eraser(size: 20);
    final original = makeLine(0, 200);
    final result = eraser.splitStrokesPartially(
      const Offset(0, 100),
      [original],
    );

    expect(result.removed, contains(original));
    expect(result.added.length, 1);
    expect(result.added.single.rawPoints.length, greaterThanOrEqualTo(1));
  });

  test('完全未碰到时 removed 和 added 都为空', () {
    final eraser = Eraser(size: 20);
    final original = makeLine(0, 200);
    final result = eraser.splitStrokesPartially(
      const Offset(500, 500),
      [original],
    );

    expect(result.removed, isEmpty);
    expect(result.added, isEmpty);
  });

  test('橡皮半径覆盖整条短线时仅移除且不新增', () {
    final eraser = Eraser(size: 20);
    final original = makeLine(100, 110);
    final result = eraser.splitStrokesPartially(
      const Offset(105, 100),
      [original],
    );

    expect(result.removed.length, 1);
    expect(result.added, isEmpty);
  });

  test('连续两次局部擦除合并为单条原子 undo diff', () {
    final eraser = Eraser(size: 15);
    final original = makeLine(0, 200);
    final strokes = [original];

    final r1 = eraser.splitStrokesPartially(const Offset(50, 100), strokes);
    strokes
      ..removeWhere(r1.removed.contains)
      ..addAll(r1.added);

    final r2 = eraser.splitStrokesPartially(const Offset(150, 100), strokes);
    strokes
      ..removeWhere(r2.removed.contains)
      ..addAll(r2.added);

    final diff = eraser.onPartialDragEnd();
    expect(diff.removed, equals([original]));
    expect(diff.added.length, 3);
  });
}
