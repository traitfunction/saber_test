import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/tools/eraser.dart';

void main() {
  group('computeDynamicEraserSize', () {
    test('enabled=false 时无论速度多快都返回 baseSize', () {
      expect(
        computeDynamicEraserSize(
          baseSize: 20.0,
          speedPxPerSec: 10000.0,
          enabled: false,
        ),
        20.0,
      );
    });

    test('慢速 (speedPxPerSec=100) 返回 baseSize', () {
      expect(
        computeDynamicEraserSize(
          baseSize: 20.0,
          speedPxPerSec: 100.0,
          enabled: true,
        ),
        20.0,
      );
    });

    test('快速 (speedPxPerSec=3000) 返回不超过上限', () {
      const baseSize = 40.0;
      const maxScale = 3.0;
      const maxSize = 90.0;
      final size = computeDynamicEraserSize(
        baseSize: baseSize,
        speedPxPerSec: 3000.0,
        enabled: true,
        maxScale: maxScale,
        maxSize: maxSize,
      );
      expect(size, lessThanOrEqualTo(baseSize * maxScale));
      expect(size, lessThanOrEqualTo(maxSize));
    });

    test('中速 (speedPxPerSec=1200) 返回值在 baseSize 与上限之间', () {
      const baseSize = 20.0;
      const maxScale = 3.0;
      final size = computeDynamicEraserSize(
        baseSize: baseSize,
        speedPxPerSec: 1200.0,
        enabled: true,
        maxScale: maxScale,
      );
      expect(size, greaterThan(baseSize));
      expect(size, lessThan(baseSize * maxScale));
    });
  });
}
