/// A divisão da SDRAM da placa entre instruções e dados: a pessoa diz quanto
/// fica para um lado e o outro recebe o resto do chip.
library;

import 'package:material_ui/material_ui.dart';

import '../memory_types.dart';
import '../tools/changes.dart';
import '../tools/models.dart';

/// A capacidade de um chip em texto: `64 MB`.
String chipCapacityText(int bytes) =>
    bytes % (1 << 20) == 0 ? '${bytes >> 20} MB' : '${bytes >> 10} KB';

String _hex(int value) => '0x${value.toRadixString(16).toUpperCase()}';

class SdramSplitCard extends StatefulWidget {
  const SdramSplitCard({
    super.key,
    required this.pending,
    required this.board,
    required this.onChanged,
  });

  final PendingDocument pending;
  final BoardInfo board;
  final VoidCallback onChanged;

  @override
  State<SdramSplitCard> createState() => _SdramSplitCardState();
}

class _SdramSplitCardState extends State<SdramSplitCard> {
  final _data = TextEditingController();
  final _instructions = TextEditingController();
  String? _dataProblem;
  String? _instructionsProblem;

  SdramSplit? get _split => sdramSplit(widget.pending.current, widget.board);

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
        : sdramShareProblem(split, part);
    setState(() {
      _dataProblem = field == _data ? problem : null;
      _instructionsProblem = field == _instructions ? problem : null;
    });
    // O que não vale não muda nada, e o campo diz por quê.
    if (problem != null) return;
    setSdramShare(widget.pending, widget.board, part!);
    _fill(field == _data ? _instructions : _data);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final split = _split;
    if (split == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final share = split.share;
    return Card(
      key: const ValueKey('sdram-split'),
      margin: const EdgeInsets.only(top: 20),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Divisão da SDRAM (chip de ${chipCapacityText(split.chip)})',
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
              key: const ValueKey('split-data'),
              controller: _data,
              decoration: InputDecoration(
                labelText: 'Dados (ex.: 60M)',
                errorText: _dataProblem,
              ),
              onChanged: (text) => _typed(_data, text),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('split-instructions'),
              controller: _instructions,
              decoration: InputDecoration(
                labelText: 'Instruções (ex.: 4M)',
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
