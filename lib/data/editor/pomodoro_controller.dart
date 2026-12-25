import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:saber/data/prefs.dart';

/// A single completed or manually logged Pomodoro focus session.
class PomodoroRecord {
  const PomodoroRecord({
    required this.startedAt,
    required this.endedAt,
    required this.durationSeconds,
    required this.plannedMinutes,
    required this.completed,
    required this.label,
  });

  final DateTime startedAt;
  final DateTime endedAt;
  final int durationSeconds;
  final int plannedMinutes;
  final bool completed;
  final String label;

  int get durationMinutes => math.max(1, (durationSeconds / 60).round());

  Map<String, dynamic> toJson() => {
        'startedAt': startedAt.toIso8601String(),
        'endedAt': endedAt.toIso8601String(),
        'durationSeconds': durationSeconds,
        'plannedMinutes': plannedMinutes,
        'completed': completed,
        'label': label,
      };

  static PomodoroRecord? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final endedStr = raw['endedAt'];
    final endedAt = endedStr is String ? DateTime.tryParse(endedStr) : null;
    if (endedAt == null) return null;
    final startedStr = raw['startedAt'];
    final durSecRaw = raw['durationSeconds'];
    final durationSeconds = durSecRaw is num
        ? durSecRaw.toInt().clamp(1, 24 * 3600)
        : 60;
    final startedAt = (startedStr is String ? DateTime.tryParse(startedStr) : null) ??
        endedAt.subtract(Duration(seconds: durationSeconds));
    final plannedRaw = raw['plannedMinutes'];
    final plannedMinutes = plannedRaw is num
        ? plannedRaw.toInt().clamp(1, 180)
        : math.max(1, (durationSeconds / 60).round());
    final completed = raw['completed'] == true;
    final labelRaw = raw['label'];
    final label = (labelRaw is String && labelRaw.trim().isNotEmpty)
        ? labelRaw.trim()
        : '专注学习';
    return PomodoroRecord(
      startedAt: startedAt,
      endedAt: endedAt,
      durationSeconds: durationSeconds,
      plannedMinutes: plannedMinutes,
      completed: completed,
      label: label,
    );
  }

  static List<PomodoroRecord> decodeList(String rawJson) {
    if (rawJson.trim().isEmpty) return <PomodoroRecord>[];
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! List) return <PomodoroRecord>[];
      return decoded
          .map(PomodoroRecord.fromJson)
          .whereType<PomodoroRecord>()
          .toList();
    } catch (_) {
      return <PomodoroRecord>[];
    }
  }

  static String encodeList(List<PomodoroRecord> list) =>
      jsonEncode([for (final r in list) r.toJson()]);
}

/// Summary statistics computed from a list of [PomodoroRecord] items.
class PomodoroStats {
  const PomodoroStats({
    required this.todayCount,
    required this.todayMinutes,
    required this.totalCount,
    required this.totalMinutes,
    required this.streakDays,
  });

  final int todayCount;
  final int todayMinutes;
  final int totalCount;
  final int totalMinutes;
  final int streakDays;

  static PomodoroStats compute(List<PomodoroRecord> records, {DateTime? now}) {
    final ref = now ?? DateTime.now();
    final todayDay = DateTime(ref.year, ref.month, ref.day);
    var todayCount = 0;
    var todaySec = 0;
    var totalSec = 0;
    final activeDays = <DateTime>{};

    for (final r in records) {
      final local = r.endedAt.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      activeDays.add(day);
      totalSec += r.durationSeconds;
      if (day == todayDay) {
        todayCount++;
        todaySec += r.durationSeconds;
      }
    }

    var streak = 0;
    var cursor = activeDays.contains(todayDay)
        ? todayDay
        : todayDay.subtract(const Duration(days: 1));
    while (activeDays.contains(cursor)) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }

    return PomodoroStats(
      todayCount: todayCount,
      todayMinutes: todaySec == 0 ? 0 : math.max(1, (todaySec / 60).round()),
      totalCount: records.length,
      totalMinutes: totalSec == 0 ? 0 : math.max(1, (totalSec / 60).round()),
      streakDays: streak,
    );
  }
}

/// Process-wide controller for the floating Pomodoro timer so the countdown
/// keeps running uninterrupted while writing, scrolling, tapping the canvas,
/// or switching between notebooks.
class PomodoroController extends ChangeNotifier {
  PomodoroController({
    bool loadFromPrefs = true,
  }) : _persist = loadFromPrefs {
    if (loadFromPrefs) {
      _records = List<PomodoroRecord>.from(
        PomodoroRecord.decodeList(stows.pomodoroRecordsJson.value),
      );
    }
  }

  static final PomodoroController instance = PomodoroController();
  static const int maxRecords = 200;

  final bool _persist;
  Timer? _ticker;

  bool _visible = false;
  bool _expanded = false;
  Offset? _position;

  int _plannedMinutes = 25;
  Duration _pausedRemaining = const Duration(minutes: 25);
  DateTime? _sessionStartedAt;
  DateTime? _targetEndAt;
  bool _finished = false;

  String _draftLabel = '';
  String _activeNoteLabel = '';

  List<PomodoroRecord> _records = <PomodoroRecord>[];
  VoidCallback? onCompleted;

  bool get visible => _visible;
  bool get expanded => _expanded;
  Offset? get position => _position;
  int get plannedMinutes => _plannedMinutes;
  bool get running => _targetEndAt != null;
  bool get finished => _finished;
  String get draftLabel => _draftLabel;
  String get effectiveLabel {
    final trimmed = _draftLabel.trim();
    if (trimmed.isNotEmpty) return trimmed;
    final note = _activeNoteLabel.trim();
    return note.isNotEmpty ? note : '专注学习';
  }

  List<PomodoroRecord> get records => List.unmodifiable(_records);

  PomodoroStats stats({DateTime? now}) =>
      PomodoroStats.compute(_records, now: now);

  Duration get remaining => remainingAt(DateTime.now());

  Duration remainingAt(DateTime now) {
    final end = _targetEndAt;
    if (end == null) return _pausedRemaining;
    final diff = end.difference(now);
    return diff.isNegative ? Duration.zero : diff;
  }

  Duration get totalDuration => Duration(minutes: _plannedMinutes);

  double get progress {
    final totalMs = totalDuration.inMilliseconds;
    if (totalMs <= 0) return 0;
    final done = totalMs - remaining.inMilliseconds;
    return (done / totalMs).clamp(0.0, 1.0);
  }

  bool get hasElapsedProgress =>
      _sessionStartedAt != null && remaining < totalDuration;

  void setActiveNoteLabel(String? noteName) {
    final next = (noteName ?? '').trim();
    if (_activeNoteLabel == next) return;
    _activeNoteLabel = next;
  }

  void setDraftLabel(String value) {
    _draftLabel = value.trim();
    notifyListeners();
  }

  void open({bool expanded = true}) {
    _visible = true;
    _expanded = expanded;
    notifyListeners();
  }

  void close() {
    _visible = false;
    _expanded = false;
    notifyListeners();
  }

  void toggleExpanded() {
    _expanded = !_expanded;
    notifyListeners();
  }

  void setExpanded(bool value) {
    if (_expanded == value) return;
    _expanded = value;
    notifyListeners();
  }

  void setPosition(Offset next, {bool notify = true}) {
    _position = next;
    if (notify) notifyListeners();
  }

  void setMinutes(int minutes) {
    final clamped = minutes.clamp(1, 180);
    _stopTicker();
    _targetEndAt = null;
    _sessionStartedAt = null;
    _finished = false;
    _plannedMinutes = clamped;
    _pausedRemaining = Duration(minutes: clamped);
    notifyListeners();
  }

  void adjustMinutes(int delta) {
    setMinutes(_plannedMinutes + delta);
  }

  void toggleRun({DateTime? now}) {
    if (running) {
      pause(now: now);
    } else {
      start(now: now);
    }
  }

  void start({DateTime? now}) {
    final ts = now ?? DateTime.now();
    if (_finished || _pausedRemaining <= Duration.zero) {
      _pausedRemaining = Duration(minutes: _plannedMinutes);
      _sessionStartedAt = ts;
      _finished = false;
    } else {
      _sessionStartedAt ??= ts;
    }
    _targetEndAt = ts.add(_pausedRemaining);
    _ensureTicker();
    notifyListeners();
  }

  void pause({DateTime? now}) {
    final end = _targetEndAt;
    if (end == null) return;
    final ts = now ?? DateTime.now();
    final diff = end.difference(ts);
    _pausedRemaining = diff.isNegative ? Duration.zero : diff;
    _targetEndAt = null;
    _stopTicker();
    notifyListeners();
  }

  void reset() {
    _stopTicker();
    _targetEndAt = null;
    _sessionStartedAt = null;
    _finished = false;
    _pausedRemaining = Duration(minutes: _plannedMinutes);
    notifyListeners();
  }

  /// Manually checks in the current session. Returns `true` if a record was
  /// added, or `false` if elapsed time was too short (< 10s).
  bool logAndReset({DateTime? now}) {
    final ts = now ?? DateTime.now();
    final elapsed = totalDuration - remainingAt(ts);
    final elapsedSeconds = elapsed.inSeconds;
    if (elapsedSeconds < 10) return false;
    final started = _sessionStartedAt ?? ts.subtract(elapsed);
    _appendRecord(
      PomodoroRecord(
        startedAt: started,
        endedAt: ts,
        durationSeconds: elapsedSeconds,
        plannedMinutes: _plannedMinutes,
        completed: elapsed >= totalDuration,
        label: effectiveLabel,
      ),
    );
    reset();
    return true;
  }

  void deleteRecord(int index) {
    if (index < 0 || index >= _records.length) return;
    _records.removeAt(index);
    _saveRecords();
    notifyListeners();
  }

  void clearRecords() {
    if (_records.isEmpty) return;
    _records.clear();
    _saveRecords();
    notifyListeners();
  }

  @visibleForTesting
  void tick({DateTime? now}) {
    final end = _targetEndAt;
    if (end == null) return;
    final ts = now ?? DateTime.now();
    if (!ts.isBefore(end)) {
      final started = _sessionStartedAt ?? ts.subtract(totalDuration);
      _targetEndAt = null;
      _pausedRemaining = Duration.zero;
      _finished = true;
      _stopTicker();
      _appendRecord(
        PomodoroRecord(
          startedAt: started,
          endedAt: ts,
          durationSeconds: totalDuration.inSeconds,
          plannedMinutes: _plannedMinutes,
          completed: true,
          label: effectiveLabel,
        ),
      );
      notifyListeners();
      onCompleted?.call();
      return;
    }
    notifyListeners();
  }

  void _appendRecord(PomodoroRecord record) {
    _records.insert(0, record);
    if (_records.length > maxRecords) {
      _records.removeRange(maxRecords, _records.length);
    }
    _saveRecords();
  }

  void _saveRecords() {
    if (!_persist) return;
    stows.pomodoroRecordsJson.value = PomodoroRecord.encodeList(_records);
  }

  void _ensureTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => tick(),
    );
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  @override
  void dispose() {
    _stopTicker();
    super.dispose();
  }
}
