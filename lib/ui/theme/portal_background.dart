import 'package:flutter/material.dart';

import 'design_tokens.dart';

/// Page background: solid navy or lavender, plus the soft brand glows.
/// Painted behind every route from [IsekaiDropApp]. Scaffolds stay
/// transparent so this shows through. No animation.
class PortalGlow extends StatelessWidget {
  const PortalGlow({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return CustomPaint(
      painter: _GlowPainter(dark: dark),
      child: const SizedBox.expand(),
    );
  }
}

class _GlowPainter extends CustomPainter {
  _GlowPainter({required this.dark});

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..color = dark ? IdColors.darkBackground : IdColors.lightBackground,
    );
    if (dark) {
      _blob(
        canvas,
        Offset(size.width * 0.50, size.height * 0.50),
        size.shortestSide * 0.72,
        const Color(0xFF7C5CFF).withValues(alpha: 0.23),
      );
      _blob(
        canvas,
        Offset(size.width * 0.92, size.height * 0.06),
        size.shortestSide * 0.48,
        const Color(0xFF28D7FF).withValues(alpha: 0.12),
      );
    } else {
      _blob(
        canvas,
        Offset(size.width * 0.08, size.height * 0.04),
        size.shortestSide * 0.62,
        const Color(0xFF7C5CFF).withValues(alpha: 0.20),
      );
      _blob(
        canvas,
        Offset(size.width * 0.96, size.height * 0.96),
        size.shortestSide * 0.58,
        const Color(0xFF28D7FF).withValues(alpha: 0.24),
      );
    }
  }

  void _blob(Canvas canvas, Offset center, double radius, Color color) {
    final shader = RadialGradient(
      colors: [color, color.withValues(alpha: 0)],
    ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.dark != dark;
}
