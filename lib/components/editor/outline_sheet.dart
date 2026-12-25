import 'package:material_ui/material_ui.dart';
import 'package:saber/data/editor/note_outline.dart';

/// Adaptive Outline & Bookmarks sheet/panel for EXP-02 & EXP-03.
class OutlineSheet extends StatefulWidget {
  const OutlineSheet({
    super.key,
    required this.outline,
    required this.currentPageIndex,
    required this.totalPages,
    required this.hasPdfPages,
    required this.onJumpTo,
    required this.onAddUserBookmark,
    required this.onRenameNode,
    required this.onDeleteNode,
    required this.onReloadPdfOutline,
  });

  final List<NoteOutlineNode> outline;
  final int currentPageIndex;
  final int totalPages;
  final bool hasPdfPages;
  final void Function(int pageIndex, {double? yRatio}) onJumpTo;
  final Future<void> Function(String title, int pageIndex, int? colorValue)
  onAddUserBookmark;
  final void Function(NoteOutlineNode node, String newTitle) onRenameNode;
  final void Function(NoteOutlineNode node) onDeleteNode;
  final Future<int> Function() onReloadPdfOutline;

  @override
  State<OutlineSheet> createState() => _OutlineSheetState();
}

class _OutlineSheetState extends State<OutlineSheet>
    with SingleTickerProviderStateMixin {
  static const _bookmarkColors = <int>[
    0xFFF59E0B, // Amber
    0xFFEF4444, // Red
    0xFF3B82F6, // Blue
    0xFF10B981, // Green
    0xFF8B5CF6, // Purple
  ];

  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _expandedIds = <String>{};
  String _query = '';
  bool _isReloading = false;
  bool _allExpanded = false;

  @override
  void initState() {
    super.initState();
    final hasPdf = NoteOutlineUtils.hasPdfOutline(widget.outline);
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: hasPdf || widget.hasPdfPages ? 0 : 1,
    );
    // Expand first level by default for quick orientation
    for (final node in widget.outline) {
      if (node.children.isNotEmpty) {
        _expandedIds.add(node.id);
      }
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _setExpandedAll(bool expand) {
    setState(() {
      _allExpanded = expand;
      _expandedIds.clear();
      if (expand) {
        void collect(List<NoteOutlineNode> list) {
          for (final n in list) {
            if (n.children.isNotEmpty) {
              _expandedIds.add(n.id);
              collect(n.children);
            }
          }
        }

        collect(widget.outline);
      }
    });
  }

  Future<void> _showAddBookmarkDialog() async {
    final controller = TextEditingController(
      text: '第 ${widget.currentPageIndex + 1} 页',
    );
    int selectedColor = _bookmarkColors.first;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('添加书签（第 ${widget.currentPageIndex + 1} 页）'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '书签标题',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final color in _bookmarkColors)
                    InkWell(
                      onTap: () => setDialogState(() => selectedColor = color),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: Color(color),
                          shape: BoxShape.circle,
                          border: selectedColor == color
                              ? Border.all(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurface,
                                  width: 2.5,
                                )
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      final title = controller.text.trim().isEmpty
          ? '第 ${widget.currentPageIndex + 1} 页'
          : controller.text.trim();
      await widget.onAddUserBookmark(
        title,
        widget.currentPageIndex,
        selectedColor,
      );
      if (mounted) setState(() {});
    }
    controller.dispose();
  }

  Future<void> _showRenameDialog(NoteOutlineNode node) async {
    final controller = TextEditingController(text: node.title);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重命名书签'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (confirmed == true && controller.text.trim().isNotEmpty) {
      widget.onRenameNode(node, controller.text.trim());
      if (mounted) setState(() {});
    }
    controller.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final pdfFiltered = NoteOutlineUtils.filter(
      widget.outline,
      _query,
      source: NoteOutlineSource.pdf,
    );
    final userFiltered = NoteOutlineUtils.filter(
      widget.outline,
      _query,
      source: NoteOutlineSource.user,
    );
    final activeNodeId = NoteOutlineUtils.findActiveNodeId(
      pdfFiltered,
      widget.currentPageIndex,
    );

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.72,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
            child: Row(
              children: [
                const Icon(Icons.bookmarks_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '目录与书签',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: '收藏当前页',
                  icon: const Icon(Icons.bookmark_add_outlined),
                  onPressed: _showAddBookmarkDialog,
                ),
                IconButton(
                  tooltip: _allExpanded ? '全部折叠' : '全部展开',
                  icon: Icon(
                    _allExpanded ? Icons.unfold_less : Icons.unfold_more,
                  ),
                  onPressed: () => _setExpandedAll(!_allExpanded),
                ),
                if (widget.hasPdfPages)
                  IconButton(
                    tooltip: '从 PDF 重新提取目录',
                    icon: _isReloading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                    onPressed: _isReloading
                        ? null
                        : () async {
                            setState(() => _isReloading = true);
                            final count = await widget.onReloadPdfOutline();
                            if (!mounted) return;
                            setState(() {
                              _isReloading = false;
                              for (final node in widget.outline) {
                                if (node.children.isNotEmpty) {
                                  _expandedIds.add(node.id);
                                }
                              }
                            });
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  count > 0
                                      ? '已提取 $count 条 PDF 目录'
                                      : '未在 PDF 中检测到自带目录',
                                ),
                              ),
                            );
                          },
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _searchController,
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                hintText: '搜索目录或书签（支持中英文）',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          TabBar(
            controller: _tabController,
            tabs: [
              Tab(text: 'PDF 目录 (${_countNodes(pdfFiltered)})'),
              Tab(text: '我的书签 (${_countNodes(userFiltered)})'),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildOutlineList(
                  pdfFiltered,
                  activeNodeId: activeNodeId,
                  emptyText: widget.hasPdfPages
                      ? '暂无 PDF 目录\n点击右上角刷新可尝试重新提取'
                      : '导入带目录的 PDF 后将自动保留原书签',
                  allowEdit: false,
                  colorScheme: colorScheme,
                ),
                _buildOutlineList(
                  userFiltered,
                  activeNodeId: null,
                  emptyText: '还没有自定义书签\n点击右上角「+」收藏当前页',
                  allowEdit: true,
                  colorScheme: colorScheme,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  int _countNodes(List<NoteOutlineNode> nodes) {
    int count = 0;
    for (final n in nodes) {
      count += 1 + _countNodes(n.children);
    }
    return count;
  }

  Widget _buildOutlineList(
    List<NoteOutlineNode> nodes, {
    required String? activeNodeId,
    required String emptyText,
    required bool allowEdit,
    required ColorScheme colorScheme,
  }) {
    if (nodes.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            emptyText,
            textAlign: TextAlign.center,
            style: TextStyle(color: colorScheme.onSurfaceVariant),
          ),
        ),
      );
    }

    final rows = <Widget>[];
    void append(List<NoteOutlineNode> list, int depth) {
      for (final node in list) {
        final hasChildren = node.children.isNotEmpty;
        final isExpanded =
            _query.trim().isNotEmpty || _expandedIds.contains(node.id);
        final isActive = activeNodeId != null && node.id == activeNodeId;
        final isCurrentExact =
            !node.isMissing && node.targetPageIndex == widget.currentPageIndex;

        rows.add(
          Material(
            color: isActive || isCurrentExact
                ? colorScheme.primaryContainer.withValues(alpha: 0.45)
                : Colors.transparent,
            child: InkWell(
              onTap: node.isMissing || node.targetPageIndex == null
                  ? null
                  : () {
                      final safePage = node.targetPageIndex!.clamp(
                        0,
                        widget.totalPages - 1,
                      );
                      Navigator.pop(context);
                      widget.onJumpTo(safePage, yRatio: node.targetYRatio);
                    },
              child: Padding(
                padding: EdgeInsets.fromLTRB(12.0 + depth * 18.0, 6, 8, 6),
                child: Row(
                  children: [
                    if (hasChildren)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        icon: Icon(
                          isExpanded
                              ? Icons.keyboard_arrow_down
                              : Icons.keyboard_arrow_right,
                          size: 20,
                        ),
                        onPressed: () => setState(() {
                          if (!_expandedIds.remove(node.id)) {
                            _expandedIds.add(node.id);
                          }
                        }),
                      )
                    else
                      const SizedBox(width: 28),
                    if (node.source == NoteOutlineSource.user)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Icon(
                          Icons.bookmark,
                          size: 18,
                          color: node.colorValue != null
                              ? Color(node.colorValue!)
                              : colorScheme.primary,
                        ),
                      ),
                    Expanded(
                      child: Text(
                        node.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: isActive || isCurrentExact
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: node.isMissing
                              ? colorScheme.onSurfaceVariant.withValues(
                                  alpha: 0.6,
                                )
                              : colorScheme.onSurface,
                          decoration: node.isMissing
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (node.isMissing)
                      Text(
                        '已删',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.error,
                        ),
                      )
                    else if (node.targetPageIndex != null)
                      Text(
                        'P.${node.targetPageIndex! + 1}',
                        style: TextStyle(
                          fontSize: 12,
                          color: isActive || isCurrentExact
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                          fontWeight: isActive || isCurrentExact
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                    if (allowEdit) ...[
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: '重命名',
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () => _showRenameDialog(node),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: '删除',
                        icon: const Icon(Icons.delete_outline, size: 18),
                        onPressed: () {
                          widget.onDeleteNode(node);
                          setState(() {});
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );

        if (hasChildren && isExpanded) {
          append(node.children, depth + 1);
        }
      }
    }

    append(nodes, 0);
    return ListView(children: rows);
  }
}
