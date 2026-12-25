import 'package:pdfrx/pdfrx.dart';

enum NoteOutlineSource { pdf, user }

/// Pure Dart, isolate-safe bookmark / outline node stored in [EditorCoreInfo].
class NoteOutlineNode {
  NoteOutlineNode({
    required this.id,
    required this.title,
    required this.targetPageIndex,
    this.targetYRatio,
    this.source = NoteOutlineSource.pdf,
    this.pdfSourceKey,
    this.pdfOriginalPage,
    this.colorValue,
    this.isMissing = false,
    List<NoteOutlineNode>? children,
  }) : children = children ?? <NoteOutlineNode>[];

  final String id;
  String title;
  int? targetPageIndex;

  /// Normalized vertical offset inside the target page (0.0 = top, 1.0 = bottom).
  double? targetYRatio;
  final NoteOutlineSource source;
  final String? pdfSourceKey;
  final int? pdfOriginalPage;
  int? colorValue;

  /// True when the original target page was deleted from the notebook.
  bool isMissing;
  final List<NoteOutlineNode> children;

  NoteOutlineNode copy() => NoteOutlineNode(
    id: id,
    title: title,
    targetPageIndex: targetPageIndex,
    targetYRatio: targetYRatio,
    source: source,
    pdfSourceKey: pdfSourceKey,
    pdfOriginalPage: pdfOriginalPage,
    colorValue: colorValue,
    isMissing: isMissing,
    children: children.map((c) => c.copy()).toList(),
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    't': title,
    if (targetPageIndex != null) 'p': targetPageIndex,
    if (targetYRatio != null) 'y': targetYRatio,
    's': source.name,
    if (pdfSourceKey != null) 'k': pdfSourceKey,
    if (pdfOriginalPage != null) 'op': pdfOriginalPage,
    if (colorValue != null) 'c': colorValue,
    if (isMissing) 'm': true,
    if (children.isNotEmpty) 'ch': children.map((c) => c.toJson()).toList(),
  };

  factory NoteOutlineNode.fromJson(Map<String, dynamic> json) {
    final sourceName = json['s'] as String?;
    final source = sourceName == NoteOutlineSource.user.name
        ? NoteOutlineSource.user
        : NoteOutlineSource.pdf;
    final rawY = json['y'];
    final rawChildren = json['ch'];
    return NoteOutlineNode(
      id: (json['id'] as String?) ?? '${json['t'] ?? ''}_${json['p'] ?? 0}',
      title: (json['t'] as String?) ?? '',
      targetPageIndex: (json['p'] as num?)?.toInt(),
      targetYRatio: rawY is num ? rawY.toDouble().clamp(0.0, 1.0) : null,
      source: source,
      pdfSourceKey: json['k'] as String?,
      pdfOriginalPage: (json['op'] as num?)?.toInt(),
      colorValue: (json['c'] as num?)?.toInt(),
      isMissing: json['m'] as bool? ?? false,
      children: rawChildren is List
          ? rawChildren
                .whereType<Map>()
                .map(
                  (e) => NoteOutlineNode.fromJson(Map<String, dynamic>.from(e)),
                )
                .toList()
          : <NoteOutlineNode>[],
    );
  }
}

abstract final class NoteOutlineUtils {
  static int _idCounter = 0;

  static String nextId(String prefix) {
    _idCounter += 1;
    return '${prefix}_${DateTime.now().microsecondsSinceEpoch}_$_idCounter';
  }

  /// Parses [List<NoteOutlineNode>] safely from an optional JSON value.
  static List<NoteOutlineNode> listFromJson(Object? raw) {
    if (raw is! List) return <NoteOutlineNode>[];
    final result = <NoteOutlineNode>[];
    for (final item in raw) {
      if (item is Map) {
        result.add(NoteOutlineNode.fromJson(Map<String, dynamic>.from(item)));
      }
    }
    return result;
  }

  /// Converts a pdfrx outline tree into [NoteOutlineNode]s mapped to notebook
  /// page indices starting at [pageOffset].
  ///
  /// When [wrapInGroupTitle] is provided (e.g. importing a second PDF into an
  /// existing notebook that already has PDF outlines), the nodes are wrapped
  /// inside a parent group node so bookmarks never overwrite each other.
  static List<NoteOutlineNode> fromPdfOutline(
    List<PdfOutlineNode> pdfNodes, {
    required int pageOffset,
    required int pdfPageCount,
    required int totalPageCount,
    required String pdfSourceKey,
    String? wrapInGroupTitle,
  }) {
    if (pdfNodes.isEmpty) return <NoteOutlineNode>[];

    NoteOutlineNode convert(PdfOutlineNode node, String pathId) {
      final rawPageNumber = node.dest?.pageNumber; // 1-based in pdfrx
      int? targetPageIndex;
      int? originalPage;

      if (rawPageNumber != null && rawPageNumber >= 1) {
        originalPage = rawPageNumber;
        final clampedPdfIdx = (rawPageNumber - 1).clamp(
          0,
          pdfPageCount > 0 ? pdfPageCount - 1 : 0,
        );
        final mapped = pageOffset + clampedPdfIdx;
        targetPageIndex = totalPageCount > 0
            ? mapped.clamp(0, totalPageCount - 1)
            : mapped;
      } else if (node.children.isEmpty && pdfPageCount > 0) {
        targetPageIndex = totalPageCount > 0
            ? pageOffset.clamp(0, totalPageCount - 1)
            : pageOffset;
      }

      final children = <NoteOutlineNode>[];
      for (int i = 0; i < node.children.length; i++) {
        children.add(convert(node.children[i], '${pathId}_$i'));
      }

      final cleanTitle = node.title.trim().isEmpty
          ? '未命名书签'
          : node.title.trim();

      return NoteOutlineNode(
        id: 'pdf_${pdfSourceKey}_$pathId',
        title: cleanTitle,
        targetPageIndex: targetPageIndex,
        targetYRatio: null,
        source: NoteOutlineSource.pdf,
        pdfSourceKey: pdfSourceKey,
        pdfOriginalPage: originalPage,
        children: children,
      );
    }

    final converted = <NoteOutlineNode>[];
    for (int i = 0; i < pdfNodes.length; i++) {
      converted.add(convert(pdfNodes[i], '$i'));
    }

    if (wrapInGroupTitle != null && wrapInGroupTitle.trim().isNotEmpty) {
      final firstPage = totalPageCount > 0
          ? pageOffset.clamp(0, totalPageCount - 1)
          : pageOffset;
      return <NoteOutlineNode>[
        NoteOutlineNode(
          id: 'pdf_group_${pdfSourceKey}_${DateTime.now().microsecondsSinceEpoch}',
          title: wrapInGroupTitle.trim(),
          targetPageIndex: firstPage,
          source: NoteOutlineSource.pdf,
          pdfSourceKey: pdfSourceKey,
          pdfOriginalPage: 1,
          children: converted,
        ),
      ];
    }

    return converted;
  }

  /// Shifts page indices at or after [insertIndex] forward by [count].
  static void remapOnInsert(
    List<NoteOutlineNode> nodes, {
    required int insertIndex,
    int count = 1,
  }) {
    if (count <= 0) return;
    for (final node in nodes) {
      if (!node.isMissing &&
          node.targetPageIndex != null &&
          node.targetPageIndex! >= insertIndex) {
        node.targetPageIndex = node.targetPageIndex! + count;
      }
      if (node.children.isNotEmpty) {
        remapOnInsert(node.children, insertIndex: insertIndex, count: count);
      }
    }
  }

  /// Updates page indices after removing `[deleteIndex, deleteIndex + count)`.
  /// Nodes targeting a deleted page are marked [NoteOutlineNode.isMissing] so
  /// they don't silently point to the wrong page.
  static void remapOnDelete(
    List<NoteOutlineNode> nodes, {
    required int deleteIndex,
    int count = 1,
  }) {
    if (count <= 0) return;
    final deleteEnd = deleteIndex + count;
    for (final node in nodes) {
      final idx = node.targetPageIndex;
      if (!node.isMissing && idx != null) {
        if (idx >= deleteIndex && idx < deleteEnd) {
          node.isMissing = true;
          node.targetPageIndex = null;
        } else if (idx >= deleteEnd) {
          node.targetPageIndex = idx - count;
        }
      }
      if (node.children.isNotEmpty) {
        remapOnDelete(node.children, deleteIndex: deleteIndex, count: count);
      }
    }
  }

  /// Remaps page indices after moving a single page from [oldIndex] to [newIndex]
  /// (using the same semantics as `pages.insert(newIndex, pages.removeAt(oldIndex))`).
  static void remapOnReorder(
    List<NoteOutlineNode> nodes, {
    required int oldIndex,
    required int newIndex,
  }) {
    if (oldIndex == newIndex) return;
    for (final node in nodes) {
      final idx = node.targetPageIndex;
      if (!node.isMissing && idx != null) {
        if (idx == oldIndex) {
          node.targetPageIndex = newIndex;
        } else if (oldIndex < newIndex && idx > oldIndex && idx <= newIndex) {
          node.targetPageIndex = idx - 1;
        } else if (newIndex < oldIndex && idx >= newIndex && idx < oldIndex) {
          node.targetPageIndex = idx + 1;
        }
      }
      if (node.children.isNotEmpty) {
        remapOnReorder(node.children, oldIndex: oldIndex, newIndex: newIndex);
      }
    }
  }

  /// Filters the tree by case-insensitive substring match while keeping
  /// ancestor nodes of matching descendants.
  static List<NoteOutlineNode> filter(
    List<NoteOutlineNode> nodes,
    String query, {
    NoteOutlineSource? source,
  }) {
    final normalized = query.trim().toLowerCase();
    final result = <NoteOutlineNode>[];

    for (final node in nodes) {
      if (source != null && node.source != source) {
        final matchedChildren = filter(node.children, query, source: source);
        result.addAll(matchedChildren);
        continue;
      }

      if (normalized.isEmpty) {
        final matchedChildren = filter(node.children, '', source: source);
        result.add(
          NoteOutlineNode(
            id: node.id,
            title: node.title,
            targetPageIndex: node.targetPageIndex,
            targetYRatio: node.targetYRatio,
            source: node.source,
            pdfSourceKey: node.pdfSourceKey,
            pdfOriginalPage: node.pdfOriginalPage,
            colorValue: node.colorValue,
            isMissing: node.isMissing,
            children: matchedChildren,
          ),
        );
        continue;
      }

      final selfMatch = node.title.toLowerCase().contains(normalized);
      final matchedChildren = filter(node.children, query, source: source);
      if (selfMatch || matchedChildren.isNotEmpty) {
        result.add(
          NoteOutlineNode(
            id: node.id,
            title: node.title,
            targetPageIndex: node.targetPageIndex,
            targetYRatio: node.targetYRatio,
            source: node.source,
            pdfSourceKey: node.pdfSourceKey,
            pdfOriginalPage: node.pdfOriginalPage,
            colorValue: node.colorValue,
            isMissing: node.isMissing,
            children: selfMatch ? node.children : matchedChildren,
          ),
        );
      }
    }

    return result;
  }

  /// Returns all page indices that have a user bookmark.
  static Set<int> collectUserBookmarkedPages(List<NoteOutlineNode> nodes) {
    final pages = <int>{};
    void visit(List<NoteOutlineNode> list) {
      for (final node in list) {
        if (node.source == NoteOutlineSource.user &&
            !node.isMissing &&
            node.targetPageIndex != null) {
          pages.add(node.targetPageIndex!);
        }
        if (node.children.isNotEmpty) visit(node.children);
      }
    }

    visit(nodes);
    return pages;
  }

  /// Finds the deepest valid node whose targetPageIndex <= [currentPageIndex]
  /// (closest preceding heading) for highlighting the active chapter.
  static String? findActiveNodeId(
    List<NoteOutlineNode> nodes,
    int currentPageIndex,
  ) {
    String? bestId;
    int bestPage = -1;

    void visit(List<NoteOutlineNode> list) {
      for (final node in list) {
        final p = node.targetPageIndex;
        if (!node.isMissing &&
            p != null &&
            p <= currentPageIndex &&
            p >= bestPage) {
          bestPage = p;
          bestId = node.id;
        }
        if (node.children.isNotEmpty) visit(node.children);
      }
    }

    visit(nodes);
    return bestId;
  }

  /// Removes a node by [id] anywhere in the tree. Returns true if removed.
  static bool removeById(List<NoteOutlineNode> nodes, String id) {
    final before = nodes.length;
    nodes.removeWhere((n) => n.id == id);
    if (nodes.length != before) return true;
    for (final node in nodes) {
      if (node.children.isNotEmpty && removeById(node.children, id)) {
        return true;
      }
    }
    return false;
  }

  /// Returns true if the tree contains any PDF-sourced outline nodes.
  static bool hasPdfOutline(List<NoteOutlineNode> nodes) {
    for (final node in nodes) {
      if (node.source == NoteOutlineSource.pdf) return true;
      if (hasPdfOutline(node.children)) return true;
    }
    return false;
  }

  /// Returns the distinct `pdfSourceKey` values already present in the tree.
  static Set<String> pdfSourceKeys(List<NoteOutlineNode> nodes) {
    final keys = <String>{};
    void visit(List<NoteOutlineNode> list) {
      for (final node in list) {
        if (node.pdfSourceKey != null) keys.add(node.pdfSourceKey!);
        if (node.children.isNotEmpty) visit(node.children);
      }
    }

    visit(nodes);
    return keys;
  }
}
