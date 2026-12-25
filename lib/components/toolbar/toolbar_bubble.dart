import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// Shared floating bubble popover anchored to a toolbar icon button so opening
/// tool/color/eraser/export options never pushes or resizes the note canvas.
abstract final class ToolbarBubble {
  static Future<void> show({
    required BuildContext context,
    required BuildContext anchorContext,
    required WidgetBuilder builder,
    double maxWidth = 340,
    double estimatedHeight = 120,
    EdgeInsets contentPadding = const EdgeInsets.all(10),
  }) {
    final renderBox = anchorContext.findRenderObject() as RenderBox?;
    final anchorRect = renderBox != null && renderBox.hasSize
        ? renderBox.localToGlobal(Offset.zero) & renderBox.size
        : Rect.fromCenter(
            center: MediaQuery.sizeOf(context).center(Offset.zero),
            width: 40,
            height: 40,
          );

    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭工具气泡',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 140),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        final screen = MediaQuery.sizeOf(dialogContext);
        final padding = MediaQuery.paddingOf(dialogContext);
        final clampedMaxWidth = min(
          maxWidth,
          max(160.0, screen.width - padding.horizontal - 24.0),
        );

        double left = anchorRect.center.dx - clampedMaxWidth / 2;
        left = left.clamp(
          padding.left + 12.0,
          max(
            padding.left + 12.0,
            screen.width - padding.right - clampedMaxWidth - 12.0,
          ),
        );

        final spaceAbove = anchorRect.top - padding.top;
        final double? top = spaceAbove >= estimatedHeight + 16
            ? null
            : (anchorRect.bottom + 10).clamp(
                padding.top + 12.0,
                max(
                  padding.top + 12.0,
                  screen.height - padding.bottom - 80.0,
                ),
              );
        final double? bottom = spaceAbove >= estimatedHeight + 16
            ? (screen.height - anchorRect.top + 10).clamp(
                padding.bottom + 12.0,
                max(
                  padding.bottom + 12.0,
                  screen.height - padding.top - 80.0,
                ),
              )
            : null;

        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              bottom: bottom,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: clampedMaxWidth,
                  maxHeight: max(140.0, screen.height - padding.vertical - 96.0),
                ),
                child: Material(
                  elevation: 8,
                  borderRadius: BorderRadius.circular(20),
                  color: ColorScheme.of(dialogContext).surfaceContainerHigh,
                  surfaceTintColor: ColorScheme.of(dialogContext).surfaceTint,
                  child: SingleChildScrollView(
                    padding: contentPadding,
                    child: builder(dialogContext),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }
}
