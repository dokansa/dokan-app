import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Icons drawn in code, for shapes that the store releases' icon font doesn't contain
/// (the font is trimmed at build time, so an over-the-air update can't add new font icons).
enum Glyph { heart, heartOutline, star, starHalf, starOutline }

class GlyphIcon extends StatelessWidget {
  const GlyphIcon(this.glyph, {super.key, this.size = 24, this.color});
  final Glyph glyph;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? const Color(0xFF000000);
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _GlyphPainter(glyph, c)),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.color);
  final Glyph glyph;
  final Color color;

  Path _heart(Size s) {
    final w = s.width, h = s.height;
    return Path()
      ..moveTo(w * .5, h * .86)
      ..cubicTo(w * .12, h * .60, w * .06, h * .40, w * .14, h * .26)
      ..cubicTo(w * .24, h * .10, w * .44, h * .12, w * .5, h * .28)
      ..cubicTo(w * .56, h * .12, w * .76, h * .10, w * .86, h * .26)
      ..cubicTo(w * .94, h * .40, w * .88, h * .60, w * .5, h * .86)
      ..close();
  }

  Path _star(Size s) {
    final cx = s.width / 2, cy = s.height * .53, ro = s.width * .46, ri = ro * .45;
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? ro : ri;
      final a = -math.pi / 2 + i * math.pi / 5;
      final pt = Offset(cx + r * math.cos(a), cy + r * math.sin(a));
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = color..isAntiAlias = true;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * .085
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    switch (glyph) {
      case Glyph.heart:
        canvas.drawPath(_heart(size), fill);
      case Glyph.heartOutline:
        canvas.drawPath(_heart(size), line);
      case Glyph.star:
        canvas.drawPath(_star(size), fill);
      case Glyph.starOutline:
        canvas.drawPath(_star(size), line);
      case Glyph.starHalf:
        final star = _star(size);
        canvas.save();
        // RTL-agnostic: fill the start half as a reader would expect for ratings (left half).
        canvas.clipRect(Rect.fromLTWH(0, 0, size.width / 2, size.height));
        canvas.drawPath(star, fill);
        canvas.restore();
        canvas.drawPath(star, line);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.glyph != glyph || old.color != color;
}
