import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show Rect;

/// A resolved internal PDF link annotation in PDF user-space coordinates.
///
/// Stores normalized `minX, minY, maxX, maxY` in PDF bottom-left Y-up
/// coordinates so hit-testing can compare `pdfX`/`pdfY` directly.
class ParsedPdfLink {
  const new({
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
    required this.targetPageIndex,
    this.targetYRatio,
    this.pageMediaMinX = 0,
    this.pageMediaMinY = 0,
    this.pageMediaWidth,
    this.pageMediaHeight,
  });

  final double minX;
  final double minY;
  final double maxX;
  final double maxY;

  /// 0-based target page index within the PDF document.
  final int targetPageIndex;

  /// Optional 0.0 (top) to 1.0 (bottom) vertical scroll position on the target
  /// page, derived from PDF `/XYZ left top zoom` destinations.
  final double? targetYRatio;

  /// Optional source page MediaBox metadata for accurate coordinate mapping.
  final double pageMediaMinX;
  final double pageMediaMinY;
  final double? pageMediaWidth;
  final double? pageMediaHeight;

  Rect get pdfRect => Rect.fromLTRB(minX, minY, maxX, maxY);

  bool containsPdfPoint(double pdfX, double pdfY) =>
      pdfX >= minX && pdfX <= maxX && pdfY >= minY && pdfY <= maxY;
}

class _MediaBox {
  const new(this.minX, this.minY, this.maxX, this.maxY);

  final double minX;
  final double minY;
  final double maxX;
  final double maxY;

  double get width => maxX - minX;
  double get height => maxY - minY;
}

class _DestTarget {
  const new(this.pageIndex, this.yRatio);

  final int pageIndex;
  final double? yRatio;
}

/// Pure-Dart, isolate-safe parser for internal PDF link annotations.
///
/// PDFium / `pdfrx` returns an empty list from `page.loadLinks()` on some PDFs
/// that use PDF 1.1 catalog `/Dests` dictionaries or bare `/Dest /name` link
/// annotations (such as PyMuPDF/Qt/Chrome merged textbooks). This parser
/// resolves:
/// - `/Catalog -> /Dests` dictionary (inline or indirect)
/// - `/Catalog -> /Names -> /Dests` name tree (recursive `/Kids` & `/Names`)
/// - Explicit destination arrays `/Dest [pageObjNum G R ...]`
/// - GoTo actions `/A << /S /GoTo /D ... >>`
/// - Optional `/XYZ left top zoom` vertical offset (`targetYRatio`)
///
/// Returns a map from 0-based PDF page index to resolved [ParsedPdfLink]s.
Map<int, List<ParsedPdfLink>> parsePdfInternalLinks(Uint8List bytes) {
  if (bytes.isEmpty) return const {};

  final text = latin1.decode(bytes);
  final objects = _extractObjectsSkippingStreams(text);
  if (objects.isEmpty) return const {};

  final catalogId = _findCatalogId(objects);
  if (catalogId == null) return const {};
  final catalogBody = objects[catalogId] ?? '';

  final pagesRootId = _matchRef(catalogBody, r'/Pages\s+(\d+)\s+\d+\s+R');
  if (pagesRootId == null) return const {};

  final pageIds = <int>[];
  final pageMediaBoxes = <int, _MediaBox>{};
  _collectPages(
    pagesRootId,
    objects,
    pageIds,
    pageMediaBoxes,
    inheritedMediaBox: null,
    visited: <int>{},
  );
  if (pageIds.isEmpty) return const {};

  final pageObjToIndex = <int, int>{
    for (int i = 0; i < pageIds.length; i++) pageIds[i]: i,
  };

  final namedDests = <String, _DestTarget>{};

  // 1) PDF 1.1 catalog /Dests dictionary (indirect or inline).
  final destsRef = _matchRef(catalogBody, r'/Dests\s+(\d+)\s+\d+\s+R');
  if (destsRef != null) {
    final destsBody = objects[destsRef];
    if (destsBody != null) {
      _parseDestsDict(destsBody, pageObjToIndex, pageMediaBoxes, pageIds, namedDests);
    }
  } else {
    final inlineDests = _extractInlineDict(catalogBody, '/Dests');
    if (inlineDests != null) {
      _parseDestsDict(inlineDests, pageObjToIndex, pageMediaBoxes, pageIds, namedDests);
    }
  }

  // 2) PDF 1.2+ catalog /Names -> /Dests name tree.
  final namesRef = _matchRef(catalogBody, r'/Names\s+(\d+)\s+\d+\s+R');
  final namesBody = namesRef != null
      ? objects[namesRef]
      : _extractInlineDict(catalogBody, '/Names');
  if (namesBody != null) {
    final destTreeRef = _matchRef(namesBody, r'/Dests\s+(\d+)\s+\d+\s+R');
    if (destTreeRef != null) {
      _parseNameTree(
        destTreeRef,
        objects,
        pageObjToIndex,
        pageMediaBoxes,
        pageIds,
        namedDests,
        visited: <int>{},
      );
    } else {
      final inlineTree = _extractInlineDict(namesBody, '/Dests');
      if (inlineTree != null) {
        _parseNameTreeBody(
          inlineTree,
          objects,
          pageObjToIndex,
          pageMediaBoxes,
          pageIds,
          namedDests,
          visited: <int>{},
        );
      }
    }
  }

  // 3) Per-page /Annots -> /Subtype /Link.
  final result = <int, List<ParsedPdfLink>>{};
  for (int pageIndex = 0; pageIndex < pageIds.length; pageIndex++) {
    final pageObjId = pageIds[pageIndex];
    final pageBody = objects[pageObjId];
    if (pageBody == null) continue;
    final annotsArray = _extractAnnotsArray(pageBody, objects);
    if (annotsArray == null) continue;

    final box = pageMediaBoxes[pageObjId];
    final links = <ParsedPdfLink>[];
    for (final m in _refPattern.allMatches(annotsArray)) {
      final annotId = int.tryParse(m.group(1)!);
      if (annotId == null) continue;
      final annotBody = objects[annotId];
      if (annotBody == null || !_linkSubtypePattern.hasMatch(annotBody)) {
        continue;
      }
      final rect = _parseRect(annotBody);
      if (rect == null) continue;
      final target = _resolveAnnotDest(
        annotBody,
        namedDests,
        pageObjToIndex,
        pageMediaBoxes,
        pageIds,
      );
      if (target == null) continue;
      links.add(
        ParsedPdfLink(
          minX: rect.$1,
          minY: rect.$2,
          maxX: rect.$3,
          maxY: rect.$4,
          targetPageIndex: target.pageIndex,
          targetYRatio: target.yRatio,
          pageMediaMinX: box?.minX ?? 0,
          pageMediaMinY: box?.minY ?? 0,
          pageMediaWidth: box?.width,
          pageMediaHeight: box?.height,
        ),
      );
    }
    if (links.isNotEmpty) {
      result[pageIndex] = links;
    }
  }

  return result;
}

final _objHeaderPattern = RegExp(r'(?:^|[\r\n])(\d+)\s+\d+\s+obj\b');
final _typeCatalogPattern = RegExp(r'/Type\s*/Catalog\b');
final _typePagesPattern = RegExp(r'/Type\s*/Pages\b');
final _typePagePattern = RegExp(r'/Type\s*/Page\b');
final _linkSubtypePattern = RegExp(r'/Subtype\s*/Link\b');
final _refPattern = RegExp(r'(\d+)\s+\d+\s+R\b');
final _mediaBoxPattern = RegExp(
  r'/MediaBox\s*\[\s*([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)\s*\]',
);
final _rectPattern = RegExp(
  r'/Rect\s*\[\s*([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)\s*\]',
);
final _kidsPattern = RegExp(r'/Kids\s*\[([^\]]*)\]');
final _destEntryArrayPattern = RegExp(
  r'/([^\s/\[\]<>()]+)\s*\[\s*(\d+)\s+\d+\s+R([^\]]*)\]',
);
final _destEntryDictPattern = RegExp(
  r'/([^\s/\[\]<>()]+)\s*<<\s*/D\s*\[\s*(\d+)\s+\d+\s+R([^\]]*)\]',
);
final _destArrayPattern = RegExp(
  r'/(?:Dest|D)\s*\[\s*(\d+)\s+\d+\s+R([^\]]*)\]',
);
final _destNamePattern = RegExp(r'/(?:Dest|D)\s*/([^\s/\[\]<>()]+)');
final _xyzPattern = RegExp(r'/XYZ\s+(?:[-\d.]+|null)\s+([-\d.]+|null)');
final _gotoPattern = RegExp(r'/S\s*/GoTo\b');

/// Extracts top-level `N G obj ... endobj` dictionaries while skipping binary
/// `stream ... endstream` payloads so huge embedded images/fonts are ignored
/// and cannot confuse `endobj` matching. Later definitions overwrite earlier
/// ones to honor PDF incremental updates.
Map<int, String> _extractObjectsSkippingStreams(String text) {
  final objs = <int, String>{};
  int pos = 0;
  final len = text.length;

  while (pos < len) {
    final match = _objHeaderPattern.matchAsPrefix(text, pos) ??
        _findNextObjHeader(text, pos);
    if (match == null) break;
    final objId = int.tryParse(match.group(1)!);
    final bodyStart = match.end;

    final endObjIdx = text.indexOf('endobj', bodyStart);
    if (endObjIdx == -1) break;

    // Only check for `stream` inside the bounded object body (usually <200 B)
    // so scanning stays strictly O(N) even with 50,000+ non-stream objects.
    final rawBody = text.substring(bodyStart, endObjIdx);
    final streamRelIdx = _findStreamKeyword(rawBody);

    if (objId != null) {
      if (streamRelIdx != -1) {
        objs[objId] = rawBody.substring(0, streamRelIdx);
        final streamAbsIdx = bodyStart + streamRelIdx;
        final endStreamIdx = text.indexOf('endstream', streamAbsIdx + 6);
        final afterStream = endStreamIdx != -1 ? endStreamIdx + 9 : endObjIdx;
        final realEndObj = text.indexOf('endobj', afterStream);
        pos = realEndObj != -1 ? realEndObj + 6 : afterStream;
      } else {
        objs[objId] = rawBody;
        pos = endObjIdx + 6;
      }
    } else {
      pos = endObjIdx + 6;
    }
  }

  return objs;
}

int _findStreamKeyword(String body) {
  int from = 0;
  while (from < body.length) {
    final idx = body.indexOf('stream', from);
    if (idx == -1) return -1;
    final prevOk =
        idx == 0 || body.codeUnitAt(idx - 1) <= 32 || body[idx - 1] == '>';
    final nextIdx = idx + 6;
    final nextOk = nextIdx < body.length &&
        (body.codeUnitAt(nextIdx) == 10 || body.codeUnitAt(nextIdx) == 13);
    if (prevOk && nextOk) return idx;
    from = nextIdx;
  }
  return -1;
}

RegExpMatch? _findNextObjHeader(String text, int start) {
  int searchFrom = start;
  final len = text.length;
  while (searchFrom < len) {
    final idx = text.indexOf('obj', searchFrom);
    if (idx == -1) return null;
    final prevOk = idx > 0 && text.codeUnitAt(idx - 1) <= 32;
    final nextIdx = idx + 3;
    final nextOk =
        nextIdx >= len ||
        text.codeUnitAt(nextIdx) <= 32 ||
        text[nextIdx] == '<' ||
        text[nextIdx] == '[' ||
        text[nextIdx] == '/';
    if (prevOk && nextOk) {
      // Never look before `start` so matching strictly advances forward.
      final lineStart = max(start, idx - 24);
      final sliceEnd = min(len, nextIdx);
      final sub = _objHeaderPattern.firstMatch(
        text.substring(lineStart, sliceEnd),
      );
      if (sub != null) {
        final match = _objHeaderPattern.matchAsPrefix(text, lineStart + sub.start);
        if (match != null && match.end > start) return match;
      }
    }
    searchFrom = idx + 3;
  }
  return null;
}

int? _findCatalogId(Map<int, String> objects) {
  int? catalogId;
  for (final entry in objects.entries) {
    if (_typeCatalogPattern.hasMatch(entry.value)) {
      catalogId = entry.key;
    }
  }
  return catalogId;
}

int? _matchRef(String body, String pattern) {
  final m = RegExp(pattern).firstMatch(body);
  return m != null ? int.tryParse(m.group(1)!) : null;
}

_MediaBox? _parseMediaBox(String body) {
  final m = _mediaBoxPattern.firstMatch(body);
  if (m == null) return null;
  final x0 = double.tryParse(m.group(1)!);
  final y0 = double.tryParse(m.group(2)!);
  final x1 = double.tryParse(m.group(3)!);
  final y1 = double.tryParse(m.group(4)!);
  if (x0 == null || y0 == null || x1 == null || y1 == null) return null;
  return _MediaBox(min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1));
}

(double, double, double, double)? _parseRect(String body) {
  final m = _rectPattern.firstMatch(body);
  if (m == null) return null;
  final x0 = double.tryParse(m.group(1)!);
  final y0 = double.tryParse(m.group(2)!);
  final x1 = double.tryParse(m.group(3)!);
  final y1 = double.tryParse(m.group(4)!);
  if (x0 == null || y0 == null || x1 == null || y1 == null) return null;
  return (min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1));
}

void _collectPages(
  int nodeId,
  Map<int, String> objects,
  List<int> pageIds,
  Map<int, _MediaBox> pageMediaBoxes, {
  required _MediaBox? inheritedMediaBox,
  required Set<int> visited,
}) {
  if (!visited.add(nodeId)) return;
  final body = objects[nodeId];
  if (body == null) return;
  final effectiveBox = _parseMediaBox(body) ?? inheritedMediaBox;

  if (_typePagesPattern.hasMatch(body)) {
    final kidsMatch = _kidsPattern.firstMatch(body);
    if (kidsMatch == null) return;
    for (final m in _refPattern.allMatches(kidsMatch.group(1)!)) {
      final childId = int.tryParse(m.group(1)!);
      if (childId != null) {
        _collectPages(
          childId,
          objects,
          pageIds,
          pageMediaBoxes,
          inheritedMediaBox: effectiveBox,
          visited: visited,
        );
      }
    }
  } else if (_typePagePattern.hasMatch(body)) {
    pageIds.add(nodeId);
    if (effectiveBox != null) {
      pageMediaBoxes[nodeId] = effectiveBox;
    }
  }
}

_DestTarget? _buildDestTarget(
  int targetPageObjId,
  String destRest,
  Map<int, int> pageObjToIndex,
  Map<int, _MediaBox> pageMediaBoxes,
  List<int> pageIds,
) {
  final pageIndex = pageObjToIndex[targetPageObjId];
  if (pageIndex == null) return null;

  double? yRatio;
  final xyz = _xyzPattern.firstMatch(destRest);
  if (xyz != null && xyz.group(1) != 'null') {
    final top = double.tryParse(xyz.group(1)!);
    final box = pageMediaBoxes[pageIds[pageIndex]];
    if (top != null && box != null && box.height > 0) {
      yRatio = ((box.maxY - top) / box.height).clamp(0.0, 1.0);
    }
  }
  return _DestTarget(pageIndex, yRatio);
}

void _parseDestsDict(
  String body,
  Map<int, int> pageObjToIndex,
  Map<int, _MediaBox> pageMediaBoxes,
  List<int> pageIds,
  Map<String, _DestTarget> out,
) {
  for (final m in _destEntryArrayPattern.allMatches(body)) {
    final name = m.group(1)!;
    final poid = int.tryParse(m.group(2)!);
    if (poid == null) continue;
    final target = _buildDestTarget(
      poid,
      m.group(3) ?? '',
      pageObjToIndex,
      pageMediaBoxes,
      pageIds,
    );
    if (target != null) out[name] = target;
  }
  for (final m in _destEntryDictPattern.allMatches(body)) {
    final name = m.group(1)!;
    final poid = int.tryParse(m.group(2)!);
    if (poid == null) continue;
    final target = _buildDestTarget(
      poid,
      m.group(3) ?? '',
      pageObjToIndex,
      pageMediaBoxes,
      pageIds,
    );
    if (target != null) out[name] = target;
  }
}

void _parseNameTree(
  int nodeId,
  Map<int, String> objects,
  Map<int, int> pageObjToIndex,
  Map<int, _MediaBox> pageMediaBoxes,
  List<int> pageIds,
  Map<String, _DestTarget> out, {
  required Set<int> visited,
}) {
  if (!visited.add(nodeId)) return;
  final body = objects[nodeId];
  if (body == null) return;
  _parseNameTreeBody(
    body,
    objects,
    pageObjToIndex,
    pageMediaBoxes,
    pageIds,
    out,
    visited: visited,
  );
}

void _parseNameTreeBody(
  String body,
  Map<int, String> objects,
  Map<int, int> pageObjToIndex,
  Map<int, _MediaBox> pageMediaBoxes,
  List<int> pageIds,
  Map<String, _DestTarget> out, {
  required Set<int> visited,
}) {
  final kidsMatch = _kidsPattern.firstMatch(body);
  if (kidsMatch != null) {
    for (final m in _refPattern.allMatches(kidsMatch.group(1)!)) {
      final childId = int.tryParse(m.group(1)!);
      if (childId != null) {
        _parseNameTree(
          childId,
          objects,
          pageObjToIndex,
          pageMediaBoxes,
          pageIds,
          out,
          visited: visited,
        );
      }
    }
  }

  final namesIdx = body.indexOf('/Names');
  if (namesIdx == -1) return;
  final arrStart = body.indexOf('[', namesIdx);
  if (arrStart == -1) return;
  final arrContent = _extractBalancedBracket(body, arrStart);
  if (arrContent == null) return;

  // Walk pairs of (stringName) followed by [pageRef ...] | << /D [pageRef ...] >> | ref.
  int i = 0;
  while (i < arrContent.length) {
    while (i < arrContent.length && arrContent.codeUnitAt(i) <= 32) {
      i++;
    }
    if (i >= arrContent.length) break;
    if (arrContent[i] != '(') {
      i++;
      continue;
    }
    final keyRes = _readPdfLiteralString(arrContent, i);
    if (keyRes == null) break;
    final key = keyRes.$1;
    i = keyRes.$2;

    while (i < arrContent.length && arrContent.codeUnitAt(i) <= 32) {
      i++;
    }
    if (i >= arrContent.length) break;

    String? valueBody;
    if (arrContent[i] == '[') {
      final inner = _extractBalancedBracket(arrContent, i);
      if (inner == null) break;
      valueBody = '[$inner]';
      i += inner.length + 2;
    } else if (arrContent.startsWith('<<', i)) {
      final inner = _extractBalancedDict(arrContent, i);
      if (inner == null) break;
      valueBody = inner;
      i += inner.length + 4;
    } else {
      final refMatch = _refPattern.matchAsPrefix(arrContent, i);
      if (refMatch != null) {
        final targetId = int.tryParse(refMatch.group(1)!);
        valueBody = targetId != null ? objects[targetId] : null;
        i = refMatch.end;
      } else {
        i++;
      }
    }

    if (valueBody != null) {
      final destMatch = RegExp(r'\[\s*(\d+)\s+\d+\s+R([^\]]*)\]').firstMatch(
        valueBody,
      );
      if (destMatch != null) {
        final poid = int.tryParse(destMatch.group(1)!);
        if (poid != null) {
          final target = _buildDestTarget(
            poid,
            destMatch.group(2) ?? '',
            pageObjToIndex,
            pageMediaBoxes,
            pageIds,
          );
          if (target != null) out[key] = target;
        }
      }
    }
  }
}

String? _extractAnnotsArray(String pageBody, Map<int, String> objects) {
  final idx = pageBody.indexOf('/Annots');
  if (idx == -1) return null;
  final after = pageBody.substring(idx + 7);
  final refMatch = RegExp(r'^\s+(\d+)\s+\d+\s+R\b').firstMatch(after);
  if (refMatch != null) {
    final annotsId = int.tryParse(refMatch.group(1)!);
    final target = annotsId != null ? objects[annotsId] : null;
    if (target == null) return null;
    final start = target.indexOf('[');
    return start != -1 ? _extractBalancedBracket(target, start) : target;
  }
  final start = after.indexOf('[');
  if (start == -1) return null;
  // Ensure there is only whitespace between /Annots and [.
  if (after.substring(0, start).trim().isNotEmpty) return null;
  return _extractBalancedBracket(after, start);
}

_DestTarget? _resolveAnnotDest(
  String annotBody,
  Map<String, _DestTarget> namedDests,
  Map<int, int> pageObjToIndex,
  Map<int, _MediaBox> pageMediaBoxes,
  List<int> pageIds,
) {
  // Check /A << /S /GoTo /D ... >> first if present.
  final actionBody = _extractInlineDict(annotBody, '/A');
  final source = (actionBody != null && _gotoPattern.hasMatch(actionBody))
      ? actionBody
      : annotBody;

  // 1) Explicit array destination: /Dest [pageObj G R ...] or /D [pageObj G R ...]
  final arrMatch = _destArrayPattern.firstMatch(source);
  if (arrMatch != null) {
    final poid = int.tryParse(arrMatch.group(1)!);
    if (poid != null) {
      return _buildDestTarget(
        poid,
        arrMatch.group(2) ?? '',
        pageObjToIndex,
        pageMediaBoxes,
        pageIds,
      );
    }
  }

  // 2) Named destination as PDF Name: /Dest /foo or /D /foo
  final nameMatch = _destNamePattern.firstMatch(source);
  if (nameMatch != null) {
    final target = namedDests[nameMatch.group(1)!];
    if (target != null) return target;
  }

  // 3) Named destination as PDF literal string: /Dest (foo) or /D (foo)
  final strKeyMatch = RegExp(r'/(?:Dest|D)\s*\(').firstMatch(source);
  if (strKeyMatch != null) {
    final parenIdx = strKeyMatch.end - 1;
    final parsed = _readPdfLiteralString(source, parenIdx);
    if (parsed != null) {
      final target = namedDests[parsed.$1];
      if (target != null) return target;
    }
  }

  return null;
}

String? _extractInlineDict(String body, String key) {
  final idx = body.indexOf(key);
  if (idx == -1) return null;
  final after = idx + key.length;
  int i = after;
  while (i < body.length && body.codeUnitAt(i) <= 32) {
    i++;
  }
  if (i + 1 >= body.length || body[i] != '<' || body[i + 1] != '<') {
    return null;
  }
  return _extractBalancedDict(body, i);
}

String? _extractBalancedDict(String s, int openIdx) {
  int depth = 0;
  int i = openIdx;
  while (i < s.length) {
    if (i + 1 < s.length && s[i] == '<' && s[i + 1] == '<') {
      depth++;
      i += 2;
    } else if (i + 1 < s.length && s[i] == '>' && s[i + 1] == '>') {
      depth--;
      if (depth == 0) return s.substring(openIdx + 2, i);
      i += 2;
    } else {
      i++;
    }
  }
  return null;
}

String? _extractBalancedBracket(String s, int openIdx) {
  int depth = 0;
  int i = openIdx;
  while (i < s.length) {
    final ch = s[i];
    if (ch == '\\') {
      i += 2;
      continue;
    }
    if (ch == '[') {
      depth++;
    } else if (ch == ']') {
      depth--;
      if (depth == 0) return s.substring(openIdx + 1, i);
    }
    i++;
  }
  return null;
}

(String, int)? _readPdfLiteralString(String s, int openParenIdx) {
  if (openParenIdx >= s.length || s[openParenIdx] != '(') return null;
  final buf = StringBuffer();
  int depth = 1;
  int i = openParenIdx + 1;
  while (i < s.length && depth > 0) {
    final ch = s[i];
    if (ch == '\\' && i + 1 < s.length) {
      buf.write(s[i + 1]);
      i += 2;
      continue;
    }
    if (ch == '(') {
      depth++;
      buf.write(ch);
    } else if (ch == ')') {
      depth--;
      if (depth > 0) buf.write(ch);
    } else {
      buf.write(ch);
    }
    i++;
  }
  return (buf.toString(), i);
}
