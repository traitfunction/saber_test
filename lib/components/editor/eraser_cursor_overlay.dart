import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

class EraserCursorState {
  const new({required this.localPosition, required this.radius});

  final Offset localPosition;
  final double radius;
}

/// Lightweight 120fps overlay that draws the live eraser circle (scaling in
/// real time with speed-based dynamic eraser size).
class EraserCursorOverlay extends StatelessWidget {
  const new({super.key, required this.cursorListenable});

  final ValueListenable<EraserCursorState?> cursorListenable;

  @override
  Widget build(BuildContext context) {
    final color = ColorScheme.of(context).primary;
    return Positioned.fill(
      child: IgnorePointer(
        child: ValueListenableBuilder<EraserCursorState?>(
          valueListenable: cursorListenable,
          builder: (context, state, _) {
            if (state == null) return const SizedBox.shrink();
            return CustomPaint(
              painter: _EraserRingPainter(state: state, color: color),
            );
          },
        ),
      ),
    );
  }
}

class _EraserRingPainter extends CustomPainter {
  new({required this.state, required this.color});

  final EraserCursorState state;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = state.localPosition;
    final r = max(4.0, state.radius);

    // Subtle translucent fill so the exact erased zone is immediately obvious.
    canvas.drawCircle(
      center,
      r,
      Paint()..color = color.withValues(alpha: 0.12),
    );

    // Crisp outer ring with contrasting white halo for dark & light pages.
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant _EraserRingPainter oldDelegate) =>
      oldDelegate.state.localPosition != state.localPosition ||
      oldDelegate.state.radius != state.radius ||
      oldDelegate.color != color;
}
