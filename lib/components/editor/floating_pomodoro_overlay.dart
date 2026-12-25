import 'dart:math' as math;
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/editor/toast_bubble.dart';
import 'package:saber/data/editor/pomodoro_controller.dart';

/// Draggable, theme-adaptive floating Pomodoro overlay living inside the
/// Editor [Stack].
///
/// - Tracks pointer deltas synchronously with a local [_dragPos] accumulator so
///   high-refresh-rate stylus input (e.g. 240Hz S Pen) drags 1:1 with zero lag
///   or dropped events.
/// - Adapts automatically to the active Material 3 [ColorScheme] (light/dark).
/// - Collapsed: sleek frosted capsule with grip handle, mini progress ring,
///   countdown, and quick play/pause button.
/// - Expanded: glass card with duration presets, +/-5m fine-tuning, task label,
///   check-in / bookmark buttons, and a persistent focus history tab.
///   Tapping outside does NOT dismiss it or reset the timer.
class FloatingPomodoroOverlay extends StatefulWidget {
  const FloatingPomodoroOverlay({
    super.key,
    required this.controller,
    required this.onAddBookmark,
  });

  final PomodoroController controller;
  final void Function(String label) onAddBookmark;

  @override
  State<FloatingPomodoroOverlay> createState() =>
      _FloatingPomodoroOverlayState();
}

class _FloatingPomodoroOverlayState extends State<FloatingPomodoroOverlay> {
  static const double _pillWidth = 172;
  static const double _pillHeight = 48;
  static const double _panelWidth = 342;
  static const double _panelEstimatedHeight = 436;
  static const double _edgePad = 12;

  int _tabIndex = 0; // 0 = timer, 1 = records
  Offset? _dragPos;
  bool _dragging = false;

  String _formatClock(Duration d) {
    final total = d.inSeconds.clamp(0, 99 * 3600);
    final hrs = total ~/ 3600;
    final mins = (total % 3600) ~/ 60;
    final secs = total % 60;
    final mm = mins.toString().padLeft(2, '0');
    final ss = secs.toString().padLeft(2, '0');
    if (hrs > 0) return '$hrs:$mm:$ss';
    return '$mm:$ss';
  }

  String _formatDateTime(DateTime dt) {
    final l = dt.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(l.year, l.month, l.day);
    final hh = l.hour.toString().padLeft(2, '0');
    final mm = l.minute.toString().padLeft(2, '0');
    if (day == today) return '今天 $hh:$mm';
    if (day == today.subtract(const Duration(days: 1))) return '昨天 $hh:$mm';
    return '${l.month}/${l.day} $hh:$mm';
  }

  Offset _clampPos(Offset raw, Size bounds, double w, double h) {
    final maxX = math.max(_edgePad, bounds.width - w - _edgePad);
    final maxY = math.max(_edgePad, bounds.height - h - _edgePad);
    return Offset(
      raw.dx.clamp(_edgePad, maxX),
      raw.dy.clamp(_edgePad, maxY),
    );
  }

  void _startDrag(Offset currentPos) {
    _dragging = true;
    _dragPos = currentPos;
  }

  void _updateDrag(Offset delta, Size bounds, double w, double h) {
    final base = _dragPos ?? widget.controller.position ?? Offset.zero;
    final next = _clampPos(base + delta, bounds, w, h);
    _dragPos = next;
    widget.controller.setPosition(next, notify: false);
    setState(() {});
  }

  void _endDrag() {
    if (!_dragging) return;
    _dragging = false;
    final settled = _dragPos;
    _dragPos = null;
    if (settled != null) {
      widget.controller.setPosition(settled, notify: false);
    }
    if (mounted) setState(() {});
  }

  Future<void> _editLabel(BuildContext context) async {
    var text = widget.controller.effectiveLabel;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('设置专注标签'),
        content: TextFormField(
          initialValue: text,
          autofocus: true,
          maxLength: 24,
          decoration: const InputDecoration(
            hintText: '例如：数值分析第1章',
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => text = v,
          onFieldSubmitted: (v) => Navigator.pop(dialogContext, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (result != null) {
      widget.controller.setDraftLabel(result);
    }
  }

  Future<void> _confirmClearRecords(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空专注记录'),
        content: const Text('确定清空全部专注历史记录吗？此操作无法撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok == true) {
      widget.controller.clearRecords();
    }
  }

  _PomodoroPalette _paletteOf(BuildContext context) {
    final cs = ColorScheme.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return _PomodoroPalette(
      isDark: isDark,
      primary: cs.primary,
      tertiary: cs.tertiary,
      onPrimary: cs.onPrimary,
      primaryContainer: cs.primaryContainer,
      onPrimaryContainer: cs.onPrimaryContainer,
      onSurface: cs.onSurface,
      onSurfaceVariant: cs.onSurfaceVariant,
      outlineVariant: cs.outlineVariant,
      surfaceStart: (isDark ? cs.surfaceContainerHigh : cs.surface)
          .withValues(alpha: isDark ? 0.90 : 0.93),
      surfaceEnd: (isDark ? cs.surfaceContainer : cs.surfaceContainerLow)
          .withValues(alpha: isDark ? 0.88 : 0.90),
      tonalBg: cs.surfaceContainerHighest
          .withValues(alpha: isDark ? 0.50 : 0.68),
      border: cs.outlineVariant.withValues(alpha: isDark ? 0.45 : 0.78),
      shadow: Colors.black.withValues(alpha: isDark ? 0.42 : 0.14),
      ringTrack: cs.outlineVariant.withValues(alpha: isDark ? 0.45 : 0.55),
      doneStart: isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A),
      doneEnd: isDark ? const Color(0xFF22C55E) : const Color(0xFF15803D),
      errorText: cs.error,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final palette = _paletteOf(context);
    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        if (!ctrl.visible) return const SizedBox.shrink();
        return LayoutBuilder(
          builder: (context, constraints) {
            final bounds = constraints.biggest;
            final w = ctrl.expanded
                ? math.min(_panelWidth, bounds.width - _edgePad * 2)
                : _pillWidth;
            final h = ctrl.expanded
                ? math.min(_panelEstimatedHeight, bounds.height - _edgePad * 2)
                : _pillHeight;
            final defaultPos = Offset(
              math.max(_edgePad, bounds.width - w - _edgePad),
              _edgePad + 8,
            );
            final rawPos = _dragPos ?? ctrl.position ?? defaultPos;
            final pos = _clampPos(rawPos, bounds, w, h);

            return Stack(
              children: [
                Positioned(
                  left: pos.dx,
                  top: pos.dy,
                  width: w,
                  child: ctrl.expanded
                      ? _buildExpandedCard(
                          context,
                          ctrl,
                          palette,
                          bounds,
                          w,
                          h,
                          pos,
                        )
                      : _buildCollapsedPill(
                          context,
                          ctrl,
                          palette,
                          bounds,
                          pos,
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildCollapsedPill(
    BuildContext context,
    PomodoroController ctrl,
    _PomodoroPalette p,
    Size bounds,
    Offset pos,
  ) {
    final accent = ctrl.finished
        ? p.doneStart
        : (ctrl.running ? p.primary : p.onSurfaceVariant);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      dragStartBehavior: DragStartBehavior.down,
      onTap: () => ctrl.setExpanded(true),
      onPanStart: (_) => _startDrag(pos),
      onPanUpdate: (d) =>
          _updateDrag(d.delta, bounds, _pillWidth, _pillHeight),
      onPanEnd: (_) => _endDrag(),
      onPanCancel: _endDrag,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: p.shadow,
              blurRadius: _dragging ? 20 : 14,
              offset: Offset(0, _dragging ? 8 : 5),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Material(
              color: Colors.transparent,
              child: Container(
                height: _pillHeight,
                padding: const EdgeInsets.only(left: 8, right: 6),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [p.surfaceStart, p.surfaceEnd],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: (ctrl.running || ctrl.finished || _dragging)
                        ? accent.withValues(alpha: p.isDark ? 0.65 : 0.55)
                        : p.border,
                    width: _dragging ? 1.5 : 1.15,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.drag_indicator_rounded,
                      size: 16,
                      color: p.onSurfaceVariant.withValues(alpha: 0.7),
                    ),
                    const SizedBox(width: 2),
                    SizedBox(
                      width: 24,
                      height: 24,
                      child: CustomPaint(
                        painter: _RingPainter(
                          progress: ctrl.progress,
                          strokeWidth: 3.0,
                          finished: ctrl.finished,
                          trackColor: p.ringTrack,
                          startColor: p.primary,
                          endColor: p.tertiary,
                          doneStart: p.doneStart,
                          doneEnd: p.doneEnd,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _formatClock(ctrl.remaining),
                        style: TextStyle(
                          color: p.onSurface,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: ctrl.toggleRun,
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: p.isDark ? 0.22 : 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          ctrl.running
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: accent,
                          size: 19,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildExpandedCard(
    BuildContext context,
    PomodoroController ctrl,
    _PomodoroPalette p,
    Size bounds,
    double w,
    double h,
    Offset pos,
  ) {
    final stats = ctrl.stats();
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: p.shadow,
            blurRadius: _dragging ? 30 : 22,
            offset: Offset(0, _dragging ? 14 : 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Material(
            color: Colors.transparent,
            child: Container(
              constraints: BoxConstraints(maxHeight: h),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [p.surfaceStart, p.surfaceEnd],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: _dragging
                      ? p.primary.withValues(alpha: 0.6)
                      : p.border,
                  width: _dragging ? 1.4 : 1.1,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Draggable top handle + header bar
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    dragStartBehavior: DragStartBehavior.down,
                    onPanStart: (_) => _startDrag(pos),
                    onPanUpdate: (d) => _updateDrag(d.delta, bounds, w, h),
                    onPanEnd: (_) => _endDrag(),
                    onPanCancel: _endDrag,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: 6),
                        Container(
                          width: 34,
                          height: 4,
                          decoration: BoxDecoration(
                            color: p.onSurfaceVariant.withValues(alpha: 0.28),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 6, 8, 8),
                          child: Row(
                            children: [
                              Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  color: p.primaryContainer,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  Icons.timer_outlined,
                                  size: 16,
                                  color: p.onPrimaryContainer,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '专注番茄钟',
                                style: TextStyle(
                                  color: p.onSurface,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Spacer(),
                              _HeaderTab(
                                label: '计时',
                                active: _tabIndex == 0,
                                palette: p,
                                onTap: () => setState(() => _tabIndex = 0),
                              ),
                              const SizedBox(width: 4),
                              _HeaderTab(
                                label: '记录 ${stats.totalCount}',
                                active: _tabIndex == 1,
                                palette: p,
                                onTap: () => setState(() => _tabIndex = 1),
                              ),
                              const SizedBox(width: 2),
                              IconButton(
                                tooltip: '收起为悬浮球',
                                visualDensity: VisualDensity.compact,
                                constraints: const BoxConstraints.tightFor(
                                  width: 30,
                                  height: 30,
                                ),
                                padding: EdgeInsets.zero,
                                icon: Icon(
                                  Icons.remove_rounded,
                                  color: p.onSurfaceVariant,
                                  size: 20,
                                ),
                                onPressed: () => ctrl.setExpanded(false),
                              ),
                              IconButton(
                                tooltip: '隐藏时钟',
                                visualDensity: VisualDensity.compact,
                                constraints: const BoxConstraints.tightFor(
                                  width: 30,
                                  height: 30,
                                ),
                                padding: EdgeInsets.zero,
                                icon: Icon(
                                  Icons.close_rounded,
                                  color: p.onSurfaceVariant,
                                  size: 18,
                                ),
                                onPressed: ctrl.close,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: p.border.withValues(alpha: 0.6)),
                  Flexible(
                    child: _tabIndex == 0
                        ? _buildTimerTab(context, ctrl, palette: p, stats: stats)
                        : _buildRecordsTab(
                            context,
                            ctrl,
                            palette: p,
                            stats: stats,
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTimerTab(
    BuildContext context,
    PomodoroController ctrl, {
    required _PomodoroPalette palette,
    required PomodoroStats stats,
  }) {
    final p = palette;
    final statusText = ctrl.finished
        ? '本轮完成 🎉'
        : (ctrl.running
            ? '专注中…'
            : (ctrl.hasElapsedProgress ? '已暂停' : '准备开始'));
    final primaryLabel = ctrl.running
        ? '暂停'
        : (ctrl.finished
            ? '再来一轮'
            : (ctrl.hasElapsedProgress ? '继续专注' : '开始专注'));

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Label chip
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => _editLabel(context),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: p.tonalBg,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: p.border.withValues(alpha: 0.6)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.label_outline_rounded,
                    size: 13.5,
                    color: p.primary,
                  ),
                  const SizedBox(width: 5),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 210),
                    child: Text(
                      ctrl.effectiveLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.onSurface,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.edit_rounded,
                    size: 11.5,
                    color: p.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          // Circular ring
          SizedBox(
            width: 142,
            height: 142,
            child: CustomPaint(
              painter: _RingPainter(
                progress: ctrl.progress,
                strokeWidth: 9.5,
                finished: ctrl.finished,
                trackColor: p.ringTrack,
                startColor: p.primary,
                endColor: p.tertiary,
                doneStart: p.doneStart,
                doneEnd: p.doneEnd,
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _formatClock(ctrl.remaining),
                      style: TextStyle(
                        color: p.onSurface,
                        fontSize: 31,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      statusText,
                      style: TextStyle(
                        color: ctrl.finished ? p.doneStart : p.onSurfaceVariant,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          // Presets + -5 / +5
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              _DurationChip(
                label: '-5',
                selected: false,
                palette: p,
                onTap: () => ctrl.adjustMinutes(-5),
              ),
              for (final m in const [15, 25, 45, 60])
                _DurationChip(
                  label: '${m}m',
                  selected: ctrl.plannedMinutes == m,
                  palette: p,
                  onTap: () => ctrl.setMinutes(m),
                ),
              _DurationChip(
                label: '+5',
                selected: false,
                palette: p,
                onTap: () => ctrl.adjustMinutes(5),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Controls
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: ctrl.finished ? p.doneStart : p.primary,
                    foregroundColor: ctrl.finished ? Colors.white : p.onPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: ctrl.toggleRun,
                  icon: Icon(
                    ctrl.running
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 19,
                  ),
                  label: Text(
                    primaryLabel,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _GhostIconButton(
                tooltip: '重置',
                icon: Icons.refresh_rounded,
                palette: p,
                onTap: ctrl.reset,
              ),
              const SizedBox(width: 6),
              _GhostIconButton(
                tooltip: '手动打卡并记录',
                icon: Icons.check_circle_outline_rounded,
                palette: p,
                onTap: () {
                  final ok = ctrl.logAndReset();
                  ToastBubble.show(
                    context,
                    message: ok ? '已记入专注记录' : '计时不足 10 秒，暂未记录',
                    icon: ok ? Icons.check_circle_outline : Icons.info_outline,
                  );
                },
              ),
              const SizedBox(width: 6),
              _GhostIconButton(
                tooltip: '在当前页添加书签',
                icon: Icons.bookmark_add_outlined,
                palette: p,
                onTap: () {
                  final mins =
                      ((ctrl.totalDuration - ctrl.remaining).inSeconds / 60)
                          .round();
                  final tag = mins > 0
                      ? '专注 ${ctrl.effectiveLabel} · ${mins}m'
                      : '专注 ${ctrl.effectiveLabel}';
                  widget.onAddBookmark(tag);
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Mini stats footer
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _tabIndex = 1),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: p.tonalBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.insights_rounded,
                    size: 14,
                    color: p.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '今日 ${stats.todayCount} 轮 · ${stats.todayMinutes} 分钟 · 连续 ${stats.streakDays} 天',
                    style: TextStyle(
                      color: p.onSurfaceVariant,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecordsTab(
    BuildContext context,
    PomodoroController ctrl, {
    required _PomodoroPalette palette,
    required PomodoroStats stats,
  }) {
    final p = palette;
    final records = ctrl.records;
    final totalHours = (stats.totalMinutes / 60).toStringAsFixed(1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _StatBox(
                title: '今日',
                value: '${stats.todayMinutes}m',
                sub: '${stats.todayCount} 轮',
                palette: p,
              ),
              const SizedBox(width: 8),
              _StatBox(
                title: '累计',
                value: '${totalHours}h',
                sub: '${stats.totalCount} 轮',
                palette: p,
              ),
              const SizedBox(width: 8),
              _StatBox(
                title: '连续',
                value: '${stats.streakDays}天',
                sub: '打卡',
                palette: p,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Flexible(
            child: records.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Text(
                      '暂无专注记录\n完成一轮番茄钟或点击「✓ 打卡」会自动保存在这里',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: p.onSurfaceVariant,
                        fontSize: 12.5,
                        height: 1.5,
                      ),
                    ),
                  )
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 224),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: records.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        color: p.border.withValues(alpha: 0.45),
                      ),
                      itemBuilder: (context, index) {
                        final r = records[index];
                        final badgeColor = r.completed ? p.doneStart : p.primary;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          child: Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: badgeColor,
                                ),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      r.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: p.onSurface,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      '${_formatDateTime(r.endedAt)} · ${r.completed ? "已完成" : "手动打卡"}',
                                      style: TextStyle(
                                        color: p.onSurfaceVariant,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: badgeColor.withValues(
                                    alpha: p.isDark ? 0.20 : 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${r.durationMinutes}m',
                                  style: TextStyle(
                                    color: badgeColor,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: '删除该条记录',
                                constraints: const BoxConstraints.tightFor(
                                  width: 26,
                                  height: 26,
                                ),
                                padding: EdgeInsets.zero,
                                icon: Icon(
                                  Icons.close_rounded,
                                  size: 14,
                                  color: p.onSurfaceVariant.withValues(
                                    alpha: 0.7,
                                  ),
                                ),
                                onPressed: () => ctrl.deleteRecord(index),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
          ),
          if (records.isNotEmpty) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: p.errorText,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => _confirmClearRecords(context),
                icon: const Icon(Icons.delete_sweep_outlined, size: 15),
                label: const Text('清空记录', style: TextStyle(fontSize: 12)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PomodoroPalette {
  const _PomodoroPalette({
    required this.isDark,
    required this.primary,
    required this.tertiary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.onSurface,
    required this.onSurfaceVariant,
    required this.outlineVariant,
    required this.surfaceStart,
    required this.surfaceEnd,
    required this.tonalBg,
    required this.border,
    required this.shadow,
    required this.ringTrack,
    required this.doneStart,
    required this.doneEnd,
    required this.errorText,
  });

  final bool isDark;
  final Color primary;
  final Color tertiary;
  final Color onPrimary;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color onSurface;
  final Color onSurfaceVariant;
  final Color outlineVariant;
  final Color surfaceStart;
  final Color surfaceEnd;
  final Color tonalBg;
  final Color border;
  final Color shadow;
  final Color ringTrack;
  final Color doneStart;
  final Color doneEnd;
  final Color errorText;
}

class _HeaderTab extends StatelessWidget {
  const _HeaderTab({
    required this.label,
    required this.active,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool active;
  final _PomodoroPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
        decoration: BoxDecoration(
          color: active ? p.primaryContainer : p.tonalBg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active
                ? p.primary.withValues(alpha: 0.45)
                : p.border.withValues(alpha: 0.4),
            width: 0.9,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? p.onPrimaryContainer : p.onSurfaceVariant,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _DurationChip extends StatelessWidget {
  const _DurationChip({
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final _PomodoroPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
        decoration: BoxDecoration(
          color: selected ? p.primaryContainer : p.tonalBg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? p.primary.withValues(alpha: 0.55)
                : p.border.withValues(alpha: 0.5),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? p.onPrimaryContainer : p.onSurface,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _GhostIconButton extends StatelessWidget {
  const _GhostIconButton({
    required this.tooltip,
    required this.icon,
    required this.palette,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final _PomodoroPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: p.tonalBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.border.withValues(alpha: 0.55)),
          ),
          child: Icon(icon, size: 18.5, color: p.onSurface),
        ),
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  const _StatBox({
    required this.title,
    required this.value,
    required this.sub,
    required this.palette,
  });

  final String title;
  final String value;
  final String sub;
  final _PomodoroPalette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
        decoration: BoxDecoration(
          color: p.tonalBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.border.withValues(alpha: 0.45)),
        ),
        child: Column(
          children: [
            Text(
              title,
              style: TextStyle(color: p.onSurfaceVariant, fontSize: 10.5),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: TextStyle(
                color: p.onSurface,
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              sub,
              style: TextStyle(
                color: p.primary,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.strokeWidth,
    required this.finished,
    required this.trackColor,
    required this.startColor,
    required this.endColor,
    required this.doneStart,
    required this.doneEnd,
  });

  final double progress;
  final double strokeWidth;
  final bool finished;
  final Color trackColor;
  final Color startColor;
  final Color endColor;
  final Color doneStart;
  final Color doneEnd;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final bgPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = trackColor;
    canvas.drawCircle(center, radius, bgPaint);

    final sweep =
        (finished ? 1.0 : (1.0 - progress)).clamp(0.0, 1.0) * 2 * math.pi;
    if (sweep <= 0.001) return;

    final fgPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(
        colors: finished ? [doneStart, doneEnd] : [startColor, endColor],
      ).createShader(rect);

    canvas.drawArc(rect, -math.pi / 2, sweep, false, fgPaint);
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.finished != finished ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.startColor != startColor ||
      oldDelegate.endColor != endColor;
}
