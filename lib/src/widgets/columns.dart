/// Os arranjos que aproveitam a largura da janela: lado a lado quando cabe,
/// um embaixo do outro quando não cabe.
library;

import 'package:material_ui/material_ui.dart';

/// A largura a partir da qual duas partes ficam lado a lado.
const wideLayout = 1100.0;

/// [left] e [right] em duas colunas numa janela larga; numa estreita, [right]
/// vem depois de [left].
class SideBySide extends StatelessWidget {
  const SideBySide({super.key, required this.left, required this.right});

  final List<Widget> left;
  final List<Widget> right;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      Widget column(List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      );
      if (right.isEmpty || constraints.maxWidth < wideLayout) {
        return column([...left, ...right]);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: column(left)),
          const SizedBox(width: 32),
          Expanded(child: column(right)),
        ],
      );
    },
  );
}

/// Blocos em grade, com quantas colunas de pelo menos [minWidth] couberem.
class CardGrid extends StatelessWidget {
  const CardGrid({super.key, required this.children, this.minWidth = 520});

  final List<Widget> children;
  final double minWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 16.0;
      final columns = ((constraints.maxWidth + gap) / (minWidth + gap))
          .floor()
          .clamp(1, 4);
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        children: [
          for (final child in children)
            // Uma chave própria da célula: remover um bloco não troca o
            // estado dos vizinhos.
            SizedBox(
              key: child.key == null ? null : ValueKey((child.key,)),
              width: width,
              child: child,
            ),
        ],
      );
    },
  );
}
