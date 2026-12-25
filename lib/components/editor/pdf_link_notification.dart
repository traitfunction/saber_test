import 'package:material_ui/material_ui.dart';

/// Bubbled from [PdfEditorImage] when the user taps an internal PDF link
/// annotation so [EditorState] can jump cleanly and push onto the back stack.
class PdfLinkJumpNotification extends Notification {
  const new({
    required this.targetPdfPageNumber,
    required this.pdfSourceKey,
    required this.sourcePageIndex,
    this.targetYRatio,
  });

  /// 1-based page number inside the source PDF document.
  final int targetPdfPageNumber;

  /// Key identifying the source PDF (file path or inline key).
  final String pdfSourceKey;

  /// Notebook page index where the link was tapped.
  final int sourcePageIndex;

  /// Optional 0.0 (top) to 1.0 (bottom) vertical offset on the target page.
  final double? targetYRatio;
}
