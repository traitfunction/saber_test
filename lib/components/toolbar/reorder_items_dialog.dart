import 'dart:convert';

import 'package:material_ui/material_ui.dart';

class ReorderableItemSpec {
  const new({
    required this.id,
    required this.label,
    this.icon,
    this.subtitle,
    this.preview,
  });

  final String id;
  final String label;
  final IconData? icon;
  final String? subtitle;
  final Widget? preview;
}

class OrderedLayout {
  const new({required this.order, required this.hidden});

  final List<String> order;
  final Set<String> hidden;
}

/// Parses a persisted layout JSON (`{"order": [...], "hidden": [...]}` or a
/// legacy flat JSON array of IDs) safely, preserving any newly added default
/// IDs at the end.
OrderedLayout parseOrderedLayout(String rawJson, List<String> defaultIds) {
  final defaultSet = defaultIds.toSet();
  final order = <String>[];
  final hidden = <String>{};

  if (rawJson.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is List) {
        for (final item in decoded) {
          if (item is String &&
              defaultSet.contains(item) &&
              !order.contains(item)) {
            order.add(item);
          }
        }
      } else if (decoded is Map) {
        final rawOrder = decoded['order'];
        if (rawOrder is List) {
          for (final item in rawOrder) {
            if (item is String &&
                defaultSet.contains(item) &&
                !order.contains(item)) {
              order.add(item);
            }
          }
        }
        final rawHidden = decoded['hidden'];
        if (rawHidden is List) {
          for (final item in rawHidden) {
            if (item is String && defaultSet.contains(item)) {
              hidden.add(item);
            }
          }
        }
      }
    } catch (_) {}
  }

  for (final id in defaultIds) {
    if (!order.contains(id)) order.add(id);
  }
  return OrderedLayout(order: order, hidden: hidden);
}

String encodeOrderedLayout(OrderedLayout layout) => jsonEncode({
  'order': layout.order,
  'hidden': layout.hidden.toList(),
});

/// Shared drag-and-drop reorder dialog used across palettes, custom colors,
/// brush presets, bottom toolbar buttons, and AppBar quick actions.
Future<OrderedLayout?> showReorderItemsDialog({
  required BuildContext context,
  required String title,
  required List<ReorderableItemSpec> items,
  required List<String> defaultOrder,
  Set<String> initialHidden = const {},
  bool allowHide = false,
  String? hintText,
}) {
  final byId = {for (final item in items) item.id: item};
  final workingOrder = items.map((e) => e.id).toList();
  final workingHidden = Set<String>.from(initialHidden);

  return showDialog<OrderedLayout>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 320,
          height: (items.length * 54.0 + (hintText != null ? 28 : 0)).clamp(
            180.0,
            420.0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hintText != null) ...[
                Text(
                  hintText,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: ColorScheme.of(context).onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
              ],
              Expanded(
                child: ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: workingOrder.length,
                  onReorderItem: (oldIndex, newIndex) {
                    setDialogState(() {
                      final moved = workingOrder.removeAt(oldIndex);
                      workingOrder.insert(newIndex, moved);
                    });
                  },
                  itemBuilder: (context, index) {
                    final id = workingOrder[index];
                    final spec = byId[id]!;
                    final isHidden = workingHidden.contains(id);
                    return Material(
                      key: ValueKey(id),
                      color: Colors.transparent,
                      child: ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 2,
                        ),
                        leading: ReorderableDragStartListener(
                          index: index,
                          child: const SizedBox(
                            width: 34,
                            height: 40,
                            child: Center(
                              child: Icon(Icons.drag_handle, size: 20),
                            ),
                          ),
                        ),
                        title: Row(
                          children: [
                            if (spec.icon != null) ...[
                              Icon(
                                spec.icon,
                                size: 16,
                                color: isHidden
                                    ? ColorScheme.of(
                                        context,
                                      ).onSurfaceVariant.withValues(alpha: 0.45)
                                    : null,
                              ),
                              const SizedBox(width: 6),
                            ],
                            Expanded(
                              child: Text(
                                spec.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isHidden
                                      ? ColorScheme.of(
                                          context,
                                        ).onSurfaceVariant
                                            .withValues(alpha: 0.5)
                                      : null,
                                ),
                              ),
                            ),
                          ],
                        ),
                        subtitle:
                            spec.preview ??
                            (spec.subtitle != null
                                ? Text(spec.subtitle!)
                                : null),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: '上移',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              icon: const Icon(
                                Icons.arrow_upward_rounded,
                                size: 16,
                              ),
                              onPressed: index == 0
                                  ? null
                                  : () => setDialogState(() {
                                      final moved = workingOrder.removeAt(
                                        index,
                                      );
                                      workingOrder.insert(index - 1, moved);
                                    }),
                            ),
                            IconButton(
                              tooltip: '下移',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              icon: const Icon(
                                Icons.arrow_downward_rounded,
                                size: 16,
                              ),
                              onPressed: index == workingOrder.length - 1
                                  ? null
                                  : () => setDialogState(() {
                                      final moved = workingOrder.removeAt(
                                        index,
                                      );
                                      workingOrder.insert(index + 1, moved);
                                    }),
                            ),
                            if (allowHide)
                              Switch.adaptive(
                                value: !isHidden,
                                onChanged: (show) {
                                  setDialogState(() {
                                    if (show) {
                                      workingHidden.remove(id);
                                    } else {
                                      // Keep at least one item visible.
                                      if (workingOrder.length -
                                              workingHidden.length >
                                          1) {
                                        workingHidden.add(id);
                                      }
                                    }
                                  });
                                },
                              ),
                          ],
                        ),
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
            onPressed: () {
              setDialogState(() {
                workingOrder
                  ..clear()
                  ..addAll(defaultOrder.where(byId.containsKey));
                workingHidden.clear();
              });
            },
            child: const Text('恢复默认'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              dialogContext,
              OrderedLayout(order: workingOrder, hidden: workingHidden),
            ),
            child: const Text('保存'),
          ),
        ],
      ),
    ),
  );
}
