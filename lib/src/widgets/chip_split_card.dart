/// A divisão de um chip da placa entre instruções e dados: a pessoa diz quanto
/// fica para um lado e o outro recebe o resto.
library;

import 'package:material_ui/material_ui.dart';

import '../memory_types.dart';
import '../tools/changes.dart';
import '../tools/models.dart';

/// A capacidade de um chip em texto: `64 MB`.
String chipCapacityText(int bytes) =>
    bytes % (1 << 20) == 0 ? '${bytes >> 20} MB' : '${bytes >> 10} KB';

String _hex(int value) => '0x${value.toRadixString(16).toUpperCase()}';

class ChipSplitCard extends StatefulWidget {
  const ChipSplitCard({
    super.key,
    required this.type,
    required this.pending,
    required this.board,
    required this.onChanged,
  });

  /// O `type` dividido: `sdram` ou `sram`.
  final String type;
  final PendingDocument pending;
  final BoardInfo board;
  final VoidCallback onChanged;

  @override
  State<ChipSplitCard> createState() => _ChipSplitCardState();
}

class _ChipSplitCardState extends State<ChipSplitCard> {
  final _data = TextEditingController();
  final _instructions = TextEditingController();
  String? _dataProblem;
  String? _instructionsProblem;

  ChipSplit? get _split => chipSplits(
    widget.pending.current,
    widget.board,
  ).where((s) => s.type == widget.type).firstOrNull;

  @override
  void initState() {
    super.initState();
    _fill(_data);
    _fill(_instructions);
  }

  @override
  void dispose() {
    _data.dispose();
    _instructions.dispose();
    super.dispose();
  }

  /// Escreve no campo o que o documento diz.
  void _fill(TextEditingController field) {
    final split = _split;
    final bytes = field == _data ? split?.data : split?.share ?? split?.size;
    field.text = bytes == null ? '' : sizeText(bytes);
  }

  void _typed(TextEditingController field, String text) {
    final split = _split!;
    final bytes = parseBytes(text.trim());
    final part = bytes == null
        ? null
        : field == _data
        ? split.chip - bytes
        : bytes;
    final problem = part == null
        ? 'Use um tamanho, como 4M ou 512K.'
        : splitShareProblem(split, part);
    setState(() {
      _dataProblem = field == _data ? problem : null;
      _instructionsProblem = field == _instructions ? problem : null;
    });
    // O que não vale não muda nada, e o campo diz por quê.
    if (problem != null) return;
    setChipShare(widget.pending, widget.board, widget.type, part!);
    _fill(field == _data ? _instructions : _data);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final split = _split;
    if (split == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final share = split.share;
    final type = widget.type;
    final name = type.toUpperCase();
    // A SDRAM mantém as chaves sem prefixo.
    final prefix = type == 'sdram' ? '' : '$type-';
    return Card(
      key: ValueKey('$type-split'),
      margin: const EdgeInsets.only(top: 20),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Divisão da $name (chip de ${chipCapacityText(split.chip)})',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              share != null
                  ? 'Os dados ficam no começo do chip e as instruções no topo. '
                        'Mude um lado e o outro recebe o resto.'
                  : 'Divisão escrita à mão: instruções a partir do byte '
                        '${split.offset == null ? '?' : _hex(split.offset!)} do '
                        'chip e dados a partir do byte '
                        '${split.dataOffset == null ? '?' : _hex(split.dataOffset!)}. '
                        'Editar um campo refaz a divisão.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              key: ValueKey('${prefix}split-data'),
              controller: _data,
              decoration: InputDecoration(
                labelText: 'Dados na $name (ex.: ${sizeText(split.chip ~/ 2)})',
                errorText: _dataProblem,
              ),
              onChanged: (text) => _typed(_data, text),
            ),
            const SizedBox(height: 12),
            TextField(
              key: ValueKey('${prefix}split-instructions'),
              controller: _instructions,
              decoration: InputDecoration(
                labelText:
                    'Instruções na $name (ex.: ${sizeText(split.chip ~/ 16)})',
                errorText: _instructionsProblem,
                helperText: share == null
                    ? null
                    : 'O programa tem '
                          '${sizeText(instructionBytes(split, share))}'
                          '${share == instructionBytes(split, share) ? '' : ': a parte menos o começo dela, que corresponde ao que vem antes no mapa (a BOOT_MEMORY e outras memórias)'}.',
                helperMaxLines: 3,
              ),
              onChanged: (text) => _typed(_instructions, text),
            ),
            const SizedBox(height: 4),
            Text(
              'Uma parte de instruções em potência de dois (4M, 8M) não custa '
              'lógica no endereço.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
