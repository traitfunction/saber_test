import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/editor/toast_bubble.dart';
import 'package:saber/data/editor/pomodoro_controller.dart';

/// Draggable floating Pomodoro overlay living inside the Editor [Stack].
///
/// - Collapsed: compact dark pill with mini ring, countdown, and play/pause dot.
///   Dragging moves it anywhere inside the canvas; tapping expands it.
/// - Expanded: rounded floating card with duration presets, +/-5m controls,
///   task label, check-in / bookmark buttons, and a full session history tab.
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
  static const double _pillWidth = 148;
  static const double _pillHeight = 46;
  static const double _panelWidth = 336;
  static const double _panelEstimatedHeight = 418;
  static const double _edgePad = 12;

  int _tabIndex = 0; // 0 = timer, 1 = records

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

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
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
            final pos = _clampPos(ctrl.position ?? defaultPos, bounds, w, h);

            return Stack(
              children: [
                Positioned(
                  left: pos.dx,
                  top: pos.dy,
                  width: w,
                  child: ctrl.expanded
                      ? _buildExpandedCard(context, ctrl, bounds, w, h, pos)
                      : _buildCollapsedPill(context, ctrl, bounds, pos),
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
    Size bounds,
    Offset pos,
  ) {
    final accent = ctrl.finished
        ? const Color(0xFF34D399)
        : (ctrl.running ? const Color(0xFF38BDF8) : const Color(0xFF94A3B8));
    return GestureDetector(
      onTap: () => ctrl.setExpanded(true),
      onPanUpdate: (details) {
        final next = _clampPos(
          pos + details.delta,
          bounds,
          _pillWidth,
          _pillHeight,
        );
        ctrl.setPosition(next);
      },
      child: Material(
        color: Colors.transparent,
        child: Container(
          height: _pillHeight,
          padding: const EdgeInsets.only(left: 10, right: 6),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xF00F172A), Color(0xF01E293B)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: accent.withValues(alpha: ctrl.running ? 0.72 : 0.35),
              width: 1.2,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x45000000),
                blurRadius: 14,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: CustomPaint(
                  painter: _RingPainter(
                    progress: ctrl.progress,
                    strokeWidth: 3.0,
                    finished: ctrl.finished,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _formatClock(ctrl.remaining),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: ctrl.toggleRun,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    ctrl.running
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    color: accent,
                    size: 18,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExpandedCard(
    BuildContext context,
    PomodoroController ctrl,
    Size bounds,
    double w,
    double h,
    Offset pos,
  ) {
    final stats = ctrl.stats();
    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: BoxConstraints(maxHeight: h),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFA0F172A), Color(0xFA1E293B), Color(0xFA172554)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: const Color(0x387DD3FC),
            width: 1.1,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 24,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Draggable header
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (details) {
                ctrl.setPosition(_clampPos(pos + details.delta, bounds, w, h));
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
                child: Row(
                  children: [
                    const Icon(
                      Icons.timer_outlined,
                      size: 17,
                      color: Color(0xFF7DD3FC),
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      '专注番茄钟',
                      style: TextStyle(
                        color: Color(0xFFF8FAFC),
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    // Segmented switch
                    _HeaderTab(
                      label: '计时',
                      active: _tabIndex == 0,
                      onTap: () => setState(() => _tabIndex = 0),
                    ),
                    const SizedBox(width: 4),
                    _HeaderTab(
                      label: '记录 ${stats.totalCount}',
                      active: _tabIndex == 1,
                      onTap: () => setState(() => _tabIndex = 1),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: '收起为悬浮球',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 30,
                        height: 30,
                      ),
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.remove_rounded,
                        color: Color(0xFFCBD5E1),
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
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Color(0xFFCBD5E1),
                        size: 18,
                      ),
                      onPressed: ctrl.close,
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: Color(0x1FFFFFFF)),
            Flexible(
              child: _tabIndex == 0
                  ? _buildTimerTab(context, ctrl, stats)
                  : _buildRecordsTab(context, ctrl, stats),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimerTab(
    BuildContext context,
    PomodoroController ctrl,
    PomodoroStats stats,
  ) {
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
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0x14FFFFFF),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: const Color(0x22FFFFFF)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.label_outline_rounded,
                    size: 13,
                    color: Color(0xFF7DD3FC),
                  ),
                  const SizedBox(width: 5),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 210),
                    child: Text(
                      ctrl.effectiveLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFE2E8F0),
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.edit_rounded,
                    size: 11,
                    color: Color(0xFF94A3B8),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Circular ring
          SizedBox(
            width: 136,
            height: 136,
            child: CustomPaint(
              painter: _RingPainter(
                progress: ctrl.progress,
                strokeWidth: 9.0,
                finished: ctrl.finished,
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _formatClock(ctrl.remaining),
                      style: const TextStyle(
                        color: Color(0xFFF8FAFC),
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      statusText,
                      style: TextStyle(
                        color: ctrl.finished
                            ? const Color(0xFF6EE7B7)
                            : const Color(0xFF94A3B8),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Presets + -5 / +5
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              _DurationChip(
                label: '-5',
                selected: false,
                onTap: () => ctrl.adjustMinutes(-5),
              ),
              for (final m in const [15, 25, 45, 60])
                _DurationChip(
                  label: '${m}m',
                  selected: ctrl.plannedMinutes == m,
                  onTap: () => ctrl.setMinutes(m),
                ),
              _DurationChip(
                label: '+5',
                selected: false,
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
                    backgroundColor: ctrl.finished
                        ? const Color(0xFF34D399)
                        : const Color(0xFF38BDF8),
                    foregroundColor: const Color(0xFF0F172A),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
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
                onTap: ctrl.reset,
              ),
              const SizedBox(width: 6),
              _GhostIconButton(
                tooltip: '手动打卡并记录',
                icon: Icons.check_circle_outline_rounded,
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
          // Mini stats footer (tap to open records)
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => _tabIndex = 1),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0x12FFFFFF),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.insights_rounded,
                    size: 13,
                    color: Color(0xFF7DD3FC),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '今日 ${stats.todayCount} 轮 · ${stats.todayMinutes} 分钟 · 连续 ${stats.streakDays} 天',
                    style: const TextStyle(
                      color: Color(0xFFCBD5E1),
                      fontSize: 11.5,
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
    PomodoroController ctrl,
    PomodoroStats stats,
  ) {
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
              ),
              const SizedBox(width: 8),
              _StatBox(
                title: '累计',
                value: '${totalHours}h',
                sub: '${stats.totalCount} 轮',
              ),
              const SizedBox(width: 8),
              _StatBox(
                title: '连续',
                value: '${stats.streakDays}天',
                sub: '打卡',
              ),
            ],
          ),
          const SizedBox(height: 10),
          Flexible(
            child: records.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Text(
                      '暂无专注记录\n完成一轮番茄钟或点击「✓ 打卡」会自动保存在这里',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 12.5,
                        height: 1.5,
                      ),
                    ),
                  )
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: records.length,
                      separatorBuilder: (_, _) => const Divider(
                        height: 1,
                        color: Color(0x18FFFFFF),
                      ),
                      itemBuilder: (context, index) {
                        final r = records[index];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          child: Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: r.completed
                                      ? const Color(0xFF34D399)
                                      : const Color(0xFF38BDF8),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      r.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFFF1F5F9),
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      '${_formatDateTime(r.endedAt)} · ${r.completed ? "已完成" : "手动打卡"}',
                                      style: const TextStyle(
                                        color: Color(0xFF94A3B8),
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                '${r.durationMinutes}m',
                                style: const TextStyle(
                                  color: Color(0xFF7DD3FC),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              IconButton(
                                tooltip: '删除该条记录',
                                constraints: const BoxConstraints.tightFor(
                                  width: 26,
                                  height: 26,
                                ),
                                padding: EdgeInsets.zero,
                                icon: const Icon(
                                  Icons.close_rounded,
                                  size: 14,
                                  color: Color(0xFF64748B),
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
                  foregroundColor: const Color(0xFFFCA5A5),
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

class _HeaderTab extends StatelessWidget {
  const _HeaderTab({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: active ? const Color(0x3338BDF8) : const Color(0x12FFFFFF),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? const Color(0xFF38BDF8) : const Color(0x20FFFFFF),
            width: 0.9,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? const Color(0xFF7DD3FC) : const Color(0xFFCBD5E1),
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
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? const Color(0x3838BDF8) : const Color(0x14FFFFFF),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? const Color(0xFF38BDF8) : const Color(0x24FFFFFF),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? const Color(0xFF7DD3FC) : const Color(0xFFE2E8F0),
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
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: const Color(0x16FFFFFF),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: const Color(0x22FFFFFF)),
          ),
          child: Icon(icon, size: 18, color: const Color(0xFFE2E8F0)),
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
  });

  final String title;
  final String value;
  final String sub;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: const Color(0x14FFFFFF),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0x1EFFFFFF)),
        ),
        child: Column(
          children: [
            Text(
              title,
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: const TextStyle(
                color: Color(0xFFF8FAFC),
                fontSize: 16,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              sub,
              style: const TextStyle(color: Color(0xFF7DD3FC), fontSize: 10.5),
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
  });

  final double progress;
  final double strokeWidth;
  final bool finished;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final bgPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = const Color(0x3394A3B8);
    canvas.drawCircle(center, radius, bgPaint);

    final sweep = (finished ? 1.0 : (1.0 - progress)).clamp(0.0, 1.0) * 2 * math.pi;
    if (sweep <= 0.001) return;

    final fgPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(
        colors: finished
            ? const [Color(0xFF34D399), Color(0xFF10B981)]
            : const [Color(0xFF38BDF8), Color(0xFF818CF8)],
      ).createShader(rect);

    canvas.drawArc(rect, -math.pi / 2, sweep, false, fgPaint);
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.finished != finished;
}
