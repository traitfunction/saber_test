import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/editor/pomodoro_controller.dart';

void main() {
  group('PomodoroRecord & stats', () {
    test('decodeList returns mutable empty list for blank or invalid JSON', () {
      final empty = PomodoroRecord.decodeList('');
      expect(empty, isEmpty);
      empty.add(
        PomodoroRecord(
          startedAt: DateTime(2026, 12, 25, 10, 0),
          endedAt: DateTime(2026, 12, 25, 10, 25),
          durationSeconds: 1500,
          plannedMinutes: 25,
          completed: true,
          label: '数值分析',
        ),
      );
      expect(empty.length, 1);

      expect(PomodoroRecord.decodeList('{bad'), isEmpty);
    });

    test('encode/decode round-trip preserves fields', () {
      final items = [
        PomodoroRecord(
          startedAt: DateTime(2026, 12, 25, 14, 0),
          endedAt: DateTime(2026, 12, 25, 14, 25),
          durationSeconds: 1500,
          plannedMinutes: 25,
          completed: true,
          label: '误差分析',
        ),
        PomodoroRecord(
          startedAt: DateTime(2026, 12, 24, 20, 0),
          endedAt: DateTime(2026, 12, 24, 20, 12),
          durationSeconds: 720,
          plannedMinutes: 25,
          completed: false,
          label: '习题打卡',
        ),
      ];
      final decoded = PomodoroRecord.decodeList(PomodoroRecord.encodeList(items));
      expect(decoded.length, 2);
      expect(decoded[0].label, '误差分析');
      expect(decoded[0].completed, isTrue);
      expect(decoded[0].durationMinutes, 25);
      expect(decoded[1].label, '习题打卡');
      expect(decoded[1].completed, isFalse);
      expect(decoded[1].durationMinutes, 12);
    });

    test('compute calculates today totals and streak days accurately', () {
      final now = DateTime(2026, 12, 25, 18, 0);
      final stats = PomodoroStats.compute([
        PomodoroRecord(
          startedAt: DateTime(2026, 12, 25, 15, 0),
          endedAt: DateTime(2026, 12, 25, 15, 25),
          durationSeconds: 1500,
          plannedMinutes: 25,
          completed: true,
          label: 'A',
        ),
        PomodoroRecord(
          startedAt: DateTime(2026, 12, 25, 16, 0),
          endedAt: DateTime(2026, 12, 25, 16, 15),
          durationSeconds: 900,
          plannedMinutes: 15,
          completed: true,
          label: 'B',
        ),
        PomodoroRecord(
          startedAt: DateTime(2026, 12, 24, 19, 0),
          endedAt: DateTime(2026, 12, 24, 19, 30),
          durationSeconds: 1800,
          plannedMinutes: 30,
          completed: true,
          label: 'C',
        ),
        PomodoroRecord(
          startedAt: DateTime(2026, 12, 22, 19, 0),
          endedAt: DateTime(2026, 12, 22, 19, 25),
          durationSeconds: 1500,
          plannedMinutes: 25,
          completed: true,
          label: 'D',
        ),
      ], now: now);

      expect(stats.todayCount, 2);
      expect(stats.todayMinutes, 40);
      expect(stats.totalCount, 4);
      expect(stats.totalMinutes, 95);
      expect(stats.streakDays, 2);
    });
  });

  group('PomodoroController', () {
    test('completing countdown auto-logs record and triggers callback', () {
      final ctrl = PomodoroController(loadFromPrefs: false);
      var completedCalls = 0;
      ctrl.onCompleted = () => completedCalls++;

      final t0 = DateTime(2026, 12, 25, 10, 0, 0);
      ctrl.setMinutes(1);
      ctrl.setDraftLabel('拉格朗日插值');
      ctrl.start(now: t0);
      expect(ctrl.running, isTrue);

      ctrl.tick(now: t0.add(const Duration(seconds: 61)));
      expect(ctrl.running, isFalse);
      expect(ctrl.finished, isTrue);
      expect(completedCalls, 1);
      expect(ctrl.records.length, 1);
      expect(ctrl.records.first.label, '拉格朗日插值');
      expect(ctrl.records.first.completed, isTrue);
      expect(ctrl.records.first.durationSeconds, 60);
      ctrl.dispose();
    });

    test('adjustMinutes clamps to 1..180 and logAndReset skips <10s', () {
      final ctrl = PomodoroController(loadFromPrefs: false);
      ctrl.setMinutes(2);
      ctrl.adjustMinutes(-10);
      expect(ctrl.plannedMinutes, 1);
      ctrl.adjustMinutes(500);
      expect(ctrl.plannedMinutes, 180);

      final t0 = DateTime(2026, 12, 25, 11, 0, 0);
      ctrl.setMinutes(25);
      ctrl.start(now: t0);
      expect(ctrl.logAndReset(now: t0.add(const Duration(seconds: 5))), isFalse);
      expect(ctrl.records, isEmpty);

      ctrl.start(now: t0);
      ctrl.pause(now: t0.add(const Duration(minutes: 10)));
      expect(ctrl.logAndReset(now: t0.add(const Duration(minutes: 10))), isTrue);
      expect(ctrl.records.length, 1);
      expect(ctrl.records.first.completed, isFalse);
      expect(ctrl.records.first.durationMinutes, 10);
      ctrl.dispose();
    });
  });
}
