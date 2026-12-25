import 'dart:math';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/tools/smart_shape_recognizer.dart';

void main() {
  group('SmartShapeRecognizer geometric (A)', () {
    test('detects straight line', () {
      final pts = [
        for (int i = 0; i <= 10; i++) Offset(i * 20.0, 50.0 + sin(i) * 1.2),
      ];
      final m = SmartShapeRecognizer.recognize([pts]);
      expect(m?.kind, SmartShapeKind.line);
    });

    test('detects rectangle', () {
      final pts = [
        for (int i = 0; i <= 6; i++) Offset(i * 30.0, 0),
        for (int i = 1; i <= 5; i++) Offset(180, i * 24.0),
        for (int i = 5; i >= 0; i--) Offset(i * 30.0, 120),
        for (int i = 4; i >= 0; i--) Offset(0, i * 24.0),
      ];
      final m = SmartShapeRecognizer.recognize([pts]);
      expect(m?.kind, SmartShapeKind.rectangle);
    });

    test('detects diamond', () {
      final pts = [
        for (int i = 0; i <= 5; i++) Offset.lerp(const Offset(100, 0), const Offset(200, 80), i / 5)!,
        for (int i = 1; i <= 5; i++) Offset.lerp(const Offset(200, 80), const Offset(100, 160), i / 5)!,
        for (int i = 1; i <= 5; i++) Offset.lerp(const Offset(100, 160), const Offset(0, 80), i / 5)!,
        for (int i = 1; i <= 5; i++) Offset.lerp(const Offset(0, 80), const Offset(100, 0), i / 5)!,
      ];
      final m = SmartShapeRecognizer.recognize([pts]);
      expect(m?.kind, SmartShapeKind.diamond);
    });

    test('detects circle and oval', () {
      final circle = [
        for (int i = 0; i <= 36; i++)
          Offset(100 + 80 * cos(i / 36 * 2 * pi), 100 + 80 * sin(i / 36 * 2 * pi)),
      ];
      expect(SmartShapeRecognizer.recognize([circle])?.kind, SmartShapeKind.circle);

      final oval = [
        for (int i = 0; i <= 36; i++)
          Offset(150 + 120 * cos(i / 36 * 2 * pi), 100 + 50 * sin(i / 36 * 2 * pi)),
      ];
      expect(SmartShapeRecognizer.recognize([oval])?.kind, SmartShapeKind.oval);
    });

    test('detects right triangle', () {
      final pts = [
        for (int i = 0; i <= 5; i++) Offset(0, i * 30.0),
        for (int i = 1; i <= 5; i++) Offset(i * 30.0, 150),
        for (int i = 1; i <= 5; i++) Offset.lerp(const Offset(150, 150), const Offset(0, 0), i / 5)!,
      ];
      final m = SmartShapeRecognizer.recognize([pts]);
      expect(m?.kind, SmartShapeKind.rightTriangle);
    });
  });

  group('SmartShapeRecognizer personal \$P templates (B)', () {
    test('matches multi-stroke custom symbol regardless of stroke order', () {
      // Train a two-stroke "+" cross.
      final horiz = [const Offset(0, 50), const Offset(100, 50)];
      final vert = [const Offset(50, 0), const Offset(50, 100)];
      final tpl = SmartShapeRecognizer.buildTemplate(
        id: 't1',
        name: '十字',
        rawStrokes: [horiz, vert],
      )!;

      // Test in reversed stroke order & reversed direction & scaled.
      final testVert = [const Offset(260, 320), const Offset(260, 120)];
      final testHoriz = [const Offset(360, 220), const Offset(160, 220)];
      final match = SmartShapeRecognizer.recognize(
        [testVert, testHoriz],
        customTemplates: [tpl],
      );
      expect(match?.kind, SmartShapeKind.customTemplate);
      expect(match?.templateName, '十字');
      expect(match?.allStrokes, hasLength(2));
    });

    test('JSON round-trips templates cleanly', () {
      final tpl = SmartShapeRecognizer.buildTemplate(
        id: 'r1',
        name: '折线',
        rawStrokes: [
          [
            const Offset(0, 20),
            const Offset(20, 0),
            const Offset(40, 40),
            const Offset(60, 20),
          ],
        ],
      )!;
      final raw = SmartShapeRecognizer.encodeTemplates([tpl]);
      final loaded = SmartShapeRecognizer.decodeTemplates(raw);
      expect(loaded, hasLength(1));
      expect(loaded.first.name, '折线');
      expect(loaded.first.cloud, isNotEmpty);
    });
  });
}
