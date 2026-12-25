import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Sleek, pill-shaped floating toast bubble that fades in gently above the
/// bottom toolbar and auto-dismisses quickly without pushing layout or using
/// heavy full-width Material SnackBars.
class ToastBubble {
  static OverlayEntry? _activeEntry;
  static Timer? _dismissTimer;

  static void dismiss() {
    _dismissTimer?.cancel();
    _dismissTimer = null;
    _activeEntry?.remove();
    _activeEntry = null;
  }

  static void show(
    BuildContext context, {
    required String message,
    IconData? icon,
    Duration duration = const Duration(milliseconds: 1400),
    String? actionLabel,
    VoidCallback? onAction,
    double bottomOffset = 88,
  }) {
    dismiss();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (overlayContext) => _ToastBubbleWidget(
        message: message,
        icon: icon,
        bottomOffset: bottomOffset,
        actionLabel: actionLabel,
        onAction: onAction == null
            ? null
            : () {
                if (_activeEntry == entry) dismiss();
                onAction();
              },
      ),
    );

    _activeEntry = entry;
    overlay.insert(entry);
    _dismissTimer = Timer(duration, () {
      if (_activeEntry == entry) {
        dismiss();
      }
    });
  }
}

class _ToastBubbleWidget extends StatefulWidget {
  const new({
    required this.message,
    this.icon,
    required this.bottomOffset,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final IconData? icon;
  final double bottomOffset;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  State<_ToastBubbleWidget> createState() => _ToastBubbleWidgetState();
}

class _ToastBubbleWidgetState extends State<_ToastBubbleWidget>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
  )..forward();

  late final _fade = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  late final _scale = Tween<double>(begin: 0.92, end: 1.0).animate(_fade);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == Brightness.dark;
    final bg = isDark
        ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.96)
        : const Color(0xFF1F2430).withValues(alpha: 0.92);
    final fg = isDark ? colorScheme.onSurface : Colors.white;
    final accent = isDark ? colorScheme.primary : const Color(0xFF8FB8FF);

    return Positioned(
      left: 24,
      right: 24,
      bottom: widget.bottomOffset,
      child: IgnorePointer(
        ignoring: widget.onAction == null,
        child: Center(
          child: FadeTransition(
            opacity: _fade,
            child: ScaleTransition(
              scale: _scale,
              child: Material(
                color: Colors.transparent,
                child: Container(
                  padding: EdgeInsets.only(
                    left: 14,
                    right: widget.onAction != null ? 6 : 14,
                    top: 8,
                    bottom: 8,
                  ),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: isDark ? 0.12 : 0.1),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.22),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.icon != null) ...[
                        Icon(widget.icon, size: 16, color: accent),
                        const SizedBox(width: 7),
                      ],
                      Flexible(
                        child: Text(
                          widget.message,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: fg,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 0.1,
                          ),
                        ),
                      ),
                      if (widget.actionLabel != null &&
                          widget.onAction != null) ...[
                        const SizedBox(width: 8),
                        InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: widget.onAction,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              widget.actionLabel!,
                              style: TextStyle(
                                color: accent,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
