import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/editor/saber_pack.dart';

void main() {
  group('SaberPack', () {
    test('parses palettes, brushes, simplified shapes, and colors', () {
      const jsonStr = '''
{
  "saberPack": 1,
  "name": "数值分析学习包",
  "palettes": [
    {"name": "敦煌色", "colors": ["#8C3B2B", "#D6A856", "#2B5B6C"]}
  ],
  "customColors": ["#112233", "0xFF445566"],
  "brushes": [
    {
      "label": "针管笔",
      "kind": "pen",
      "size": 1.8,
      "thinning": 0.0,
      "pressureEnabled": false,
      "defaultColor": "#223344"
    }
  ],
  "shapes": [
    {
      "name": "对勾",
      "strokes": [
        [[0.0, 0.5], [0.35, 0.9], [1.0, 0.1]]
      ]
    }
  ]
}
''';
      final pack = SaberPack.tryParse(jsonStr);
      expect(pack, isNotNull);
      expect(pack!.name, '数值分析学习包');
      expect(pack.palettes, hasLength(1));
      expect(pack.palettes.first.colors, hasLength(3));
      expect(pack.customColors, [0xFF112233, 0xFF445566]);
      expect(pack.brushes, hasLength(1));
      expect(pack.brushes.first.label, '针管笔');
      expect(pack.brushes.first.pressureEnabled, isFalse);
      expect(pack.shapes, hasLength(1));
      expect(pack.shapes.first.name, '对勾');
      expect(pack.shapes.first.cloud, isNotEmpty);
      expect(pack.summaryText(), contains('1 套色盘'));
      expect(pack.summaryText(), contains('1 个笔刷'));
      expect(pack.summaryText(), contains('1 个形状'));
    });

    test('round-trips toPrettyJson cleanly', () {
      final pack = SaberPack.tryParse(
        '{"palettes":[{"name":"P","colors":["#ABCDEF"]}]}',
      )!;
      final reparsed = SaberPack.tryParse(pack.toPrettyJson());
      expect(reparsed, isNotNull);
      expect(reparsed!.palettes.first.name, 'P');
      expect(reparsed.palettes.first.colors.first, 0xFFABCDEF);
    });
  });
}
