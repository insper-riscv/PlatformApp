/// O ícone de um lápis mágico: o lápis em diagonal com brilhos em volta.
library;

import 'package:material_ui/material_ui.dart';

/// Desenhado aqui, na cor e no tamanho do tema dos ícones.
class MagicPencilIcon extends StatelessWidget {
  const MagicPencilIcon({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    return CustomPaint(
      size: Size.square(theme.size ?? 24),
      painter: _MagicPencil(
        theme.color ?? Theme.of(context).colorScheme.onSurface,
      ),
    );
  }
}

class _MagicPencil extends CustomPainter {
  const _MagicPencil(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()..color = color;

    // A ponta, o corpo e a borracha, separados por uma folga.
    Path shape(List<Offset> points) => Path()..addPolygon(points, true);
    canvas
      ..drawPath(
        shape(const [Offset(1, 23), Offset(2.8, 17.4), Offset(6.6, 21.2)]),
        paint,
      )
      ..drawPath(
        shape(const [
          Offset(3.5, 16.7),
          Offset(15.2, 5),
          Offset(19, 8.8),
          Offset(7.3, 20.5),
        ]),
        paint,
      )
      ..drawPath(
        shape(const [
          Offset(16, 4.2),
          Offset(18.6, 1.6),
          Offset(22.4, 5.4),
          Offset(19.8, 8),
        ]),
        paint,
      );

    // Os brilhos: estrelas de quatro pontas.
    for (final (center, radius) in const [
      (Offset(5, 6), 3.6),
      (Offset(19.5, 15), 3.2),
      (Offset(14, 20.5), 2.6),
    ]) {
      final inner = radius * 0.28;
      canvas.drawPath(
        shape([
          center.translate(0, -radius),
          center.translate(inner, -inner),
          center.translate(radius, 0),
          center.translate(inner, inner),
          center.translate(0, radius),
          center.translate(-inner, inner),
          center.translate(-radius, 0),
          center.translate(-inner, -inner),
        ]),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_MagicPencil old) => old.color != color;
}
