import 'package:material_ui/material_ui.dart';
import 'package:saber/data/editor/html_import_helper.dart';

/// Dialog for choosing print layout options before converting HTML to PDF.
class HtmlImportDialog extends StatefulWidget {
  const new({super.key, required this.fileName});

  final String fileName;

  @override
  State<HtmlImportDialog> createState() => _HtmlImportDialogState();
}

class _HtmlImportDialogState extends State<HtmlImportDialog> {
  var _marginPreset = HtmlMarginPreset.normal;
  var _fontScale = 1.0;
  var _avoidFormulaBreak = true;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('导入 HTML 为笔记'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.fileName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          const Text('页边距 / 笔记留白'),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final preset in HtmlMarginPreset.values)
                ChoiceChip(
                  label: Text(preset.label),
                  selected: _marginPreset == preset,
                  onSelected: (_) => setState(() => _marginPreset = preset),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Text('字体缩放 ${(_fontScale * 100).round()}%'),
              Expanded(
                child: Slider(
                  value: _fontScale,
                  min: 0.8,
                  max: 1.4,
                  divisions: 12,
                  onChanged: (v) => setState(() => _fontScale = v),
                ),
              ),
            ],
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _avoidFormulaBreak,
            title: const Text('防公式 / 矩阵 / 例题断页'),
            subtitle: const Text('自动注入 break-inside: avoid 并等待 MathJax 渲染'),
            onChanged: (v) => setState(() => _avoidFormulaBreak = v),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            HtmlImportOptions(
              marginPreset: _marginPreset,
              fontScale: _fontScale,
              avoidFormulaBreak: _avoidFormulaBreak,
            ),
          ),
          child: const Text('转换并导入'),
        ),
      ],
    );
  }
}
