import 'package:material_ui/material_ui.dart';

/// Vector silhouettes are redrawn from the web project's 24-unit, 1.75 stroke icon kit.
enum NeuroGlyph {
  home,
  book,
  chart,
  user,
  quiz,
  assignment,
  materials,
  attendance,
  users,
  chevron,
}

class NeuroIcon extends StatelessWidget {
  const NeuroIcon(this.glyph, {super.key, this.color, this.size = 22});
  final NeuroGlyph glyph;
  final Color? color;
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _Painter(
          glyph,
          color ??
              IconTheme.of(context).color ??
              Theme.of(context).colorScheme.onSurface,
        ),
      ),
    ),
  );
}

class _Painter extends CustomPainter {
  _Painter(this.g, this.color);
  final NeuroGlyph g;
  final Color color;
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 24, s.height / 24);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void draw(Path p) => c.drawPath(p, pen);
    void rr(double x, double y, double w, double h, double r) => c.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
      pen,
    );
    void circ(double x, double y, double r) =>
        c.drawCircle(Offset(x, y), r, pen);
    switch (g) {
      case NeuroGlyph.home:
        rr(3.5, 3.5, 7, 8, 1);
        rr(13.5, 3.5, 7, 5, 1);
        rr(13.5, 11.5, 7, 9, 1);
        rr(3.5, 14.5, 7, 6, 1);
        break;
      case NeuroGlyph.book:
        draw(
          Path()
            ..moveTo(12, 6.5)
            ..cubicTo(10, 5, 7, 4.5, 3.5, 5)
            ..lineTo(3.5, 18.5)
            ..cubicTo(7, 18, 10, 18.5, 12, 20)
            ..cubicTo(14, 18.5, 17, 18, 20.5, 18.5)
            ..lineTo(20.5, 5)
            ..cubicTo(17, 4.5, 14, 5, 12, 6.5)
            ..close()
            ..moveTo(12, 6.5)
            ..lineTo(12, 20),
        );
        break;
      case NeuroGlyph.chart:
        draw(
          Path()
            ..moveTo(4, 20)
            ..lineTo(20, 20)
            ..moveTo(7, 16)
            ..lineTo(7, 11)
            ..moveTo(12, 16)
            ..lineTo(12, 7)
            ..moveTo(17, 16)
            ..lineTo(17, 8),
        );
        break;
      case NeuroGlyph.user:
        circ(12, 8.5, 3.5);
        draw(
          Path()
            ..moveTo(5, 20)
            ..arcToPoint(
              const Offset(19, 20),
              radius: const Radius.circular(7),
            ),
        );
        break;
      case NeuroGlyph.quiz:
        rr(5, 4.5, 14, 16.5, 1.5);
        draw(
          Path()
            ..moveTo(9, 3)
            ..lineTo(15, 3)
            ..lineTo(15, 6)
            ..lineTo(9, 6)
            ..close()
            ..moveTo(9, 11)
            ..lineTo(15, 11)
            ..moveTo(9, 15)
            ..lineTo(15, 15),
        );
        break;
      case NeuroGlyph.assignment:
        draw(
          Path()
            ..moveTo(7, 3)
            ..lineTo(14, 3)
            ..lineTo(19, 8)
            ..lineTo(19, 21)
            ..lineTo(7, 21)
            ..close()
            ..moveTo(14, 3)
            ..lineTo(14, 8)
            ..lineTo(19, 8),
        );
        break;
      case NeuroGlyph.materials:
        draw(
          Path()
            ..moveTo(3, 7)
            ..lineTo(3, 18)
            ..quadraticBezierTo(3, 20, 5, 20)
            ..lineTo(19, 20)
            ..quadraticBezierTo(21, 20, 21, 18)
            ..lineTo(21, 8)
            ..quadraticBezierTo(21, 6, 19, 6)
            ..lineTo(11, 6)
            ..lineTo(9, 4)
            ..lineTo(5, 4)
            ..quadraticBezierTo(3, 4, 3, 7)
            ..close(),
        );
        break;
      case NeuroGlyph.attendance:
        circ(10, 8.5, 3.5);
        draw(
          Path()
            ..moveTo(3.5, 20)
            ..arcToPoint(
              const Offset(15, 15.8),
              radius: const Radius.circular(6.5),
            )
            ..moveTo(15.5, 18)
            ..lineTo(17.5, 20)
            ..lineTo(21.5, 15.5),
        );
        break;
      case NeuroGlyph.users:
        circ(9, 8.5, 3.2);
        draw(
          Path()
            ..moveTo(3, 19.5)
            ..arcToPoint(
              const Offset(15, 19.5),
              radius: const Radius.circular(6),
            )
            ..moveTo(15.5, 5.6)
            ..arcToPoint(
              const Offset(15.5, 11.4),
              radius: const Radius.circular(3.2),
            )
            ..moveTo(17.5, 13.8)
            ..quadraticBezierTo(21, 15, 21, 19.5),
        );
        break;
      case NeuroGlyph.chevron:
        draw(
          Path()
            ..moveTo(9, 6)
            ..lineTo(15, 12)
            ..lineTo(9, 18),
        );
        break;
    }
  }

  @override
  bool shouldRepaint(_Painter p) => p.g != g || p.color != color;
}
