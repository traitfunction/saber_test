import 'package:material_ui/material_ui.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/smart_shape_recognizer.dart';

/// Dialog for managing user-recorded personal shape templates (`$P` point cloud).
/// Users can draw any single- or multi-stroke symbol (e.g. resistor, brace,
/// integral, checkmark, flowchart icon) and `形状画笔 → 自由识别` learns it
/// immediately with zero model training or network calls.
class CustomShapeTemplateDialog extends StatefulWidget {
  const new({super.key});

  @override
  State<CustomShapeTemplateDialog> createState() =>
      _CustomShapeTemplateDialogState();
}

class _CustomShapeTemplateDialogState extends State<CustomShapeTemplateDialog> {
  late List<CustomShapeTemplate> _templates =
      SmartShapeRecognizer.decodeTemplates(
        stows.customShapeTemplatesJson.value,
      );

  void _save() {
    stows.customShapeTemplatesJson.value =
        SmartShapeRecognizer.encodeTemplates(_templates);
  }

  Future<void> _addTemplate() async {
    final created = await showDialog<CustomShapeTemplate>(
      context: context,
      builder: (_) => const _RecordTemplateDialog(),
    );
    if (created == null || !mounted) return;
    setState(() {
      _templates.insert(0, created);
      _save();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return AlertDialog(
      title: const Text('我的自定义形状库'),
      content: SizedBox(
        width: 340,
        height: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '自己画 1~3 笔录入符号，使用「自由识别」画类似形状即可自动吸附还原（支持多笔、不挑笔画顺序）。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _templates.isEmpty
                  ? Center(
                      child: Text(
                        '还没有自定义形状\n点下方「录入新形状」开始教它认吧',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    )
                  : ListView.separated(
                      itemCount: _templates.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final tpl = _templates[i];
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                          ),
                          leading: SizedBox(
                            width: 42,
                            height: 42,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: CustomPaint(
                                painter: _TemplatePreviewPainter(
                                  tpl.canonicalStrokes,
                                  colorScheme.primary,
                                ),
                              ),
                            ),
                          ),
                          title: Text(tpl.name),
                          subtitle: Text('${tpl.canonicalStrokes.length} 笔'),
                          trailing: IconButton(
                            tooltip: '删除',
                            icon: Icon(
                              Icons.delete_outline,
                              size: 18,
                              color: colorScheme.error,
                            ),
                            onPressed: () => setState(() {
                              _templates.removeAt(i);
                              _save();
                            }),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('完成'),
        ),
        FilledButton.icon(
          onPressed: _addTemplate,
          icon: const Icon(Icons.add, size: 16),
          label: const Text('录入新形状'),
        ),
      ],
    );
  }
}

class _RecordTemplateDialog extends StatefulWidget {
  const new();

  @override
  State<_RecordTemplateDialog> createState() => _RecordTemplateDialogState();
}

class _RecordTemplateDialogState extends State<_RecordTemplateDialog> {
  final _nameController = TextEditingController();
  final _strokes = <List<Offset>>[];
  List<Offset>? _activeStroke;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return AlertDialog(
      title: const Text('录入新形状'),
      content: SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: '形状名称（如：电阻、积分号、五角星）',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              height: 210,
              width: double.infinity,
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colorScheme.outlineVariant),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (d) => setState(() {
                    _activeStroke = [d.localPosition];
                  }),
                  onPanUpdate: (d) => setState(() {
                    _activeStroke?.add(d.localPosition);
                  }),
                  onPanEnd: (_) => setState(() {
                    final s = _activeStroke;
                    if (s != null && s.length >= 2) {
                      _strokes.add(s);
                    }
                    _activeStroke = null;
                  }),
                  child: Stack(
                    children: [
                      if (_strokes.isEmpty && _activeStroke == null)
                        Center(
                          child: Text(
                            '在此区域手绘你要录入的形状\n（支持多笔连续画完）',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      CustomPaint(
                        size: Size.infinite,
                        painter: _PadPainter(
                          strokes: _strokes,
                          active: _activeStroke,
                          color: colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _strokes.isEmpty
                      ? null
                      : () => setState(() => _strokes.removeLast()),
                  child: const Text('撤销一笔'),
                ),
                TextButton(
                  onPressed: _strokes.isEmpty
                      ? null
                      : () => setState(() => _strokes.clear()),
                  child: const Text('清空'),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameController.text.trim();
            if (name.isEmpty || _strokes.isEmpty) return;
            final tpl = SmartShapeRecognizer.buildTemplate(
              id: 'tpl_${DateTime.now().millisecondsSinceEpoch}',
              name: name,
              rawStrokes: _strokes,
            );
            if (tpl != null) Navigator.pop(context, tpl);
          },
          child: const Text('保存模板'),
        ),
      ],
    );
  }
}

class _PadPainter extends CustomPainter {
  new({required this.strokes, required this.active, required this.color});

  final List<List<Offset>> strokes;
  final List<Offset>? active;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    void drawPoly(List<Offset> pts) {
      if (pts.length < 2) return;
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(path, paint);
    }

    for (final s in strokes) {
      drawPoly(s);
    }
    if (active != null) drawPoly(active!);
  }

  @override
  bool shouldRepaint(covariant _PadPainter oldDelegate) => true;
}

class _TemplatePreviewPainter extends CustomPainter {
  new(this.strokes, this.color);

  final List<List<Offset>> strokes;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    const pad = 7.0;
    final w = size.width - pad * 2;
    final h = size.height - pad * 2;
    for (final s in strokes) {
      if (s.length < 2) continue;
      final path = Path()
        ..moveTo(pad + s.first.dx * w, pad + s.first.dy * h);
      for (int i = 1; i < s.length; i++) {
        path.lineTo(pad + s[i].dx * w, pad + s[i].dy * h);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _TemplatePreviewPainter oldDelegate) => false;
}
