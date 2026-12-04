/// A página de memória: o barramento de endereços, a memória de
/// inicialização e as memórias de instruções e de dados, com o tipo de cada
/// uma e as caches. Os valores vêm do `platform.yaml` e quem confere é o
/// Tools.
library;

import 'package:material_ui/material_ui.dart';

import '../memory_types.dart';
import '../tools/changes.dart';
import '../tools/models.dart';
import 'columns.dart';
import 'sdram_split.dart';

/// As potências de dois de 512 B a 128 MB.
final _bootSizes = [
  for (var bytes = 512; bytes <= 128 << 20; bytes <<= 1)
    bytes >= 1 << 20
        ? '${bytes >> 20}M'
        : bytes >= 1024
        ? '${bytes >> 10}K'
        : '$bytes',
];

String _address(int value) =>
    '0x${value.toRadixString(16).toUpperCase().padLeft(8, '0')}';

/// Uma opção do seletor: o `type` do `platform.yaml` e, na memória simulada,
/// o `storage`. A chave é o `type`, ou `lut` para a simulada em LUTs.
const _choices = {
  'onchip': (
    type: 'onchip',
    label: 'Blocos da FPGA, dentro do Core',
    text: 'O núcleo lê os blocos de RAM da FPGA pela própria porta, sem cache.',
  ),
  'emulated': (
    type: 'emulated',
    label: 'Em blocos de RAM',
    text:
        'Usa os blocos de RAM da FPGA, no barramento, e imita o atraso de um '
        'chip.',
  ),
  'lut': (
    type: 'emulated',
    label: 'Em LUTs',
    text:
        'Usa as LUTs da FPGA em vez dos blocos de RAM, no barramento, e imita o '
        'atraso de um chip.',
  ),
  'flash': (
    type: 'flash',
    label: 'FLASH NOR',
    text: 'O programa fica no chip de FLASH.',
  ),
  'sdram': (type: 'sdram', label: 'SDRAM', text: 'O chip de SDRAM da placa.'),
  'sram': (type: 'sram', label: 'SRAM', text: 'O chip de SRAM da placa.'),
};

/// Os grupos do seletor, na ordem.
const _groups = {
  'RAM interna do Core': ['onchip'],
  'Memória simulada': ['emulated', 'lut'],
  'Chips da placa': ['flash', 'sdram', 'sram'],
};

/// O que vale quando há mais de uma memória de instruções.
const _severalLimits =
    'As memórias de instruções ficam em seguida no mesmo mapa; os dados '
    'continuam numa memória só.\n'
    '• A primeira vem colada na BOOT. As seguintes começam onde a anterior '
    'termina, ou no endereço escrito.\n'
    '• O boot, os bancos A/B e a cache ficam na primeira.\n'
    '• Carregar um programa na placa já gravada só escreve a primeira: um '
    'programa que passa dela é recusado.\n'
    '• Uma simulada depois da primeira só muda recompilando a FPGA, e a FLASH '
    'NOR depois da primeira não é gravada por nenhuma ferramenta.\n'
    '• Com uma na SDRAM, a cache de instruções é obrigatória.\n'
    '• O SDK da aba Software (C, C++ e Rust) ainda exige uma só memória de '
    'instruções.';

class MemoryForm extends StatelessWidget {
  const MemoryForm({
    super.key,
    required this.pending,
    required this.onChanged,
    required this.hasBoard,
    this.board,
    this.revision = 0,
    this.several = SeveralMemories.oldTools,
    this.lutStorage = false,
  });

  /// Se o `describe` diz que o Tools monta a memória simulada em LUTs.
  final bool lutStorage;

  /// Se o Tools e a base do projeto aceitam várias memórias de instrução.
  final SeveralMemories several;

  final PendingDocument pending;
  final VoidCallback onChanged;

  /// Os alvos sem placa não têm cache nem bancos na FLASH.
  final bool hasBoard;

  /// A placa do projeto; sem ela o tipo das memórias só é mostrado.
  final BoardInfo? board;

  /// Muda quando o documento é alterado fora do formulário, para os campos
  /// nascerem de novo.
  final int revision;

  void _set(List<Object> path, Object? value) {
    pending.set(path, value);
    onChanged();
  }

  Widget _field(
    String key,
    String label,
    List<Object> path, {
    String? helper,
    bool number = false,
  }) => TextFormField(
    key: ValueKey(key),
    initialValue: '${valueAt(pending.current, path) ?? ''}',
    decoration: InputDecoration(labelText: label, helperText: helper),
    onChanged: (text) {
      final value = text.trim();
      if (value.isEmpty) return;
      _set(path, number ? int.tryParse(value) ?? value : value);
    },
  );

  /// O tamanho de uma memória. Num chip da placa, o campo diz a capacidade
  /// dele e acusa o que passa dela, sem mudar o que foi escrito.
  Widget _size(String side, int index, String type) {
    final board = this.board;
    final chip = board == null ? null : chipBytes(board, type);
    final capacity = chip == null ? null : chipCapacityText(chip);
    return TextFormField(
      key: ValueKey('size-$side-$index'),
      initialValue:
          '${valueAt(pending.current, ['memory', side, index, 'size']) ?? ''}',
      decoration: InputDecoration(
        labelText: 'Tamanho (ex.: 64K)',
        helperText: capacity == null
            ? null
            : 'O chip desta placa tem $capacity.'
                  // A janela do roteador, que o Tools confere.
                  '${type == 'flash' && instructionMemories(pending.current).length == 1 ? ' Com uma só memória de instruções, o Tools aceita até 1 MB nela.' : ''}',
        helperMaxLines: 3,
      ),
      autovalidateMode: AutovalidateMode.always,
      validator: (text) {
        final bytes = parseBytes(text?.trim());
        return chip != null && bytes != null && bytes > chip
            ? 'Passa do chip: o desta placa tem $capacity.'
            : null;
      },
      onChanged: (text) {
        final value = text.trim();
        if (value.isEmpty) return;
        _set(['memory', side, index, 'size'], value);
      },
    );
  }

  /// Os tipos que a memória pode passar a ter; vazio só mostra o dela.
  List<String> _offered(String side, int index) {
    final board = this.board;
    if (board == null) return const [];
    final count = instructionMemories(pending.current).length;
    if (side == 'data') {
      if (index > 0) return const [];
      // Com várias de instruções, os dois lados ficam no barramento.
      return [
        for (final type in memoryTypes(board, side))
          if (count < 2 || type != 'onchip') type,
      ];
    }
    if (count < 2) return memoryTypes(board, side);
    // Um Tools antigo não confere várias: só dá para remover as de depois.
    if (index > 0 && several != SeveralMemories.supported) return const [];
    return instructionTypes(board, pending.current, index);
  }

  void _choose(String side, int index, String choice) {
    final type = _choices[choice]?.type ?? choice;
    index == 0
        ? setMemoryType(pending, board!, side, type)
        : setInstructionType(pending, board!, index, type);
    if (type == 'emulated') {
      setStorage(pending, side, index, choice == 'lut' ? 'lut' : null);
    }
    onChanged();
  }

  /// O seletor, em grupos com título. Um grupo sem opção não aparece.
  Widget _type(BuildContext context, String side, int index, String type) {
    final offered = _offered(side, index);
    final lut =
        valueAt(pending.current, ['memory', side, index, 'storage']) == 'lut';
    final selected = type == 'emulated' && lut ? 'lut' : type;
    final choices = {
      for (final name in offered) ...[
        name,
        if (name == 'emulated' && lutStorage) 'lut',
      ],
      selected,
    };
    final small = Theme.of(context).textTheme.bodySmall;
    final text = _choices[selected]?.text;
    Widget chip(String name) => ChoiceChip(
      key: ValueKey(
        index == 0 ? 'type-$side-$name' : 'type-$side-$index-$name',
      ),
      avatar: const Icon(Icons.sd_storage_outlined, size: 18),
      label: Text(_choices[name]?.label ?? name),
      // A marca cobriria o ícone.
      showCheckmark: false,
      selected: name == selected,
      onSelected: offered.isEmpty ? null : (_) => _choose(side, index, name),
    );
    final known = _groups.values.expand((names) => names).toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final group in {
          ..._groups,
          'Outro': [
            for (final name in choices)
              if (!known.contains(name)) name,
          ],
        }.entries)
          if (group.value.any(choices.contains)) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: Text(
                group.key,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in group.value)
                  if (choices.contains(name)) chip(name),
              ],
            ),
          ],
        if (text != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 8),
            child: Text(text, style: small),
          ),
      ],
    );
  }

  Widget _cache(String side, int index, String name) {
    final path = <Object>['memory', side, index, 'cache'];
    final cache = valueAt(pending.current, path);
    final on = cache is Map;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: ValueKey('cache-$side-$index'),
          contentPadding: EdgeInsets.zero,
          title: Text('Cache de $name'),
          value: on,
          onChanged: (enabled) {
            if (enabled) {
              _set(path, pending.savedAt(path) ?? {'size_bits': 32768});
            } else {
              pending.delete(path);
              onChanged();
            }
          },
        ),
        if (on)
          _field('cache-size-$side-$index', 'Tamanho da cache, em bits', [
            ...path,
            'size_bits',
          ], number: true),
      ],
    );
  }

  /// Os bancos A/B. O Tools calcula os dois e o que depende deles, então a
  /// chave só diz se `flash.banks` existe.
  Widget _banks() {
    const path = <Object>['flash', 'banks'];
    final on = valueAt(pending.current, path) != null;
    return SwitchListTile(
      key: const ValueKey('flash-banks'),
      contentPadding: EdgeInsets.zero,
      title: const Text('Bancos A/B na FLASH'),
      subtitle: Text(
        on
            ? 'Uma atualização grava um banco e mantém o outro. O programa '
                  'precisa caber em um banco.'
            : 'O programa usa a FLASH inteira e o boot salta direto para ele.',
      ),
      value: on,
      onChanged: (enabled) {
        // Voltar ao estado salvo não deixa alteração nenhuma.
        pending.revert(['flash']);
        if (enabled != (pending.savedAt(path) != null)) {
          enabled ? pending.set(path, 'auto') : pending.delete(path);
        }
        // Uma BOOT menor que 4K muda onde a primeira memória começa.
        final boot = _bootEnd;
        if (boot != null && boot < 4096) _moveFirst(_glued(boot));
        onChanged();
      },
    );
  }

  static const _romBase = <Object>['memory', 'instructions', 0, 'base'];

  /// Onde a BOOT_MEMORY termina; null sem ela.
  int? get _bootEnd =>
      parseBytes(valueAt(pending.current, ['memory', 'boot', 'size']));

  /// Os bancos A/B alinham a FLASH em 4K.
  bool get _banked => valueAt(pending.current, ['flash', 'banks']) != null;

  /// Onde a primeira memória de instruções começa: colada na BOOT.
  int _glued(int boot) => _banked && boot < 4096 ? 4096 : boot;

  /// Põe a primeira memória em [address]; o que já era do arquivo não vira
  /// alteração.
  void _moveFirst(int address) {
    if (parseBytes(valueAt(pending.current, _romBase)) == null) return;
    pending.revert(_romBase);
    if (parseBytes(pending.savedAt(_romBase)) != address) {
      pending.set(_romBase, _address(address));
    }
    if (board != null) settleSdram(pending, board!);
  }

  /// O endereço da primeira memória, que segue o tamanho da BOOT.
  Widget _gluedBase(Map<dynamic, dynamic> memory) {
    final boot = _bootEnd!;
    final glued = _glued(boot);
    final base = parseBytes(memory['base']);
    return TextFormField(
      key: const ValueKey('base-instructions-0'),
      initialValue: '${memory['base'] ?? _address(glued)}',
      readOnly: true,
      decoration: InputDecoration(
        labelText: 'Endereço inicial',
        helperText: [
          'Colada na BOOT_MEMORY: muda junto com o tamanho dela.',
          if (_banked && boot < 4096)
            'Com os bancos A/B ela começa em 4K, o alinhamento deles.',
          if (base != null && base != glued)
            'O arquivo deixa um intervalo; mudar o tamanho da BOOT a cola de '
                'novo.',
        ].join(' '),
        helperMaxLines: 3,
      ),
    );
  }

  /// O endereço de uma memória depois da primeira: vazio a deixa colada na
  /// anterior. Quem diz se um intervalo vale é o Tools.
  Widget _freeBase(int index, int? at, Map<dynamic, dynamic> memory) {
    final path = <Object>['memory', 'instructions', index, 'base'];
    return TextFormField(
      key: ValueKey('base-instructions-$index'),
      initialValue: '${memory['base'] ?? ''}',
      decoration: InputDecoration(
        labelText: 'Endereço inicial (vazio: logo depois da anterior)',
        helperText: memory['base'] == null && at != null
            ? 'Começa em ${_address(at)}.'
            : 'O Tools recusa em Conferir o que não aceitar.',
      ),
      onChanged: (text) {
        final value = text.trim();
        pending.revert(path);
        value.isEmpty ? pending.delete(path) : pending.set(path, value);
        if (board != null) settleSdram(pending, board!);
        onChanged();
      },
    );
  }

  /// Muda o tamanho da BOOT. Ela começa em zero e a primeira memória de
  /// instruções vem colada nela; a RAM que ficaria por baixo vai para depois
  /// das instruções.
  void _bootSize(String? size) {
    final bytes = parseBytes(size);
    if (bytes == null) return;
    const boot = <Object>['memory', 'boot', 'size'];
    const ram = <Object>['memory', 'data', 0, 'base'];
    pending.revert(boot);
    pending.set(boot, size);
    if (parseBytes(valueAt(pending.current, _romBase)) != null) {
      final next = _glued(bytes);
      _moveFirst(next);
      // Com várias memórias, a RAM tem de ficar depois de todas.
      int? romSize = 0;
      for (final memory in instructionMemories(pending.current)) {
        final size = parseBytes(memory['size']);
        romSize = romSize == null || size == null ? null : romSize + size;
      }
      final ramBase = parseBytes(valueAt(pending.current, ram));
      final ramSize = parseBytes(
        valueAt(pending.current, ['memory', 'data', 0, 'size']),
      );
      if (romSize != null &&
          ramBase != null &&
          ramSize != null &&
          next + romSize > ramBase) {
        var step = 4096;
        while (step < ramSize) {
          step <<= 1;
        }
        pending.set(ram, _address((next + romSize + step - 1) ~/ step * step));
      }
    }
    onChanged();
  }

  List<Widget> _side(
    BuildContext context,
    String side,
    String title,
    String name,
    SdramSplit? split, {
    Widget? banks,
  }) {
    final list = valueAt(pending.current, ['memory', side]);
    if (list is! List) return const [];
    final first = list.firstOrNull;
    final instructions = side == 'instructions';
    final bases = instructions
        ? instructionBases(pending.current)
        : const <int?>[];
    return [
      _title(context, title),
      // O que vale para o lado inteiro vem antes das memórias. A cache é a da
      // primeira, e só existe para uma memória no barramento.
      ?banks,
      if (hasBoard && first is Map && first['type'] != 'onchip')
        _cache(side, 0, name),
      for (var i = 0; i < list.length; i++)
        if (list[i] case final Map<dynamic, dynamic> memory) ...[
          if (list.length > 1)
            Row(
              children: [
                Expanded(child: _title(context, 'Memória ${i + 1}')),
                // A primeira nunca sai: o boot, os bancos e a cache são dela.
                if (instructions && i > 0 && board != null)
                  IconButton(
                    key: ValueKey('remove-instruction-$i'),
                    tooltip: 'Remover a memória ${i + 1}',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () {
                      removeInstructionMemory(pending, board!, i);
                      onChanged();
                    },
                  ),
              ],
            ),
          if (memory['type'] != null)
            _type(context, side, i, '${memory['type']}'),
          if (instructions && i == 0 && _bootEnd != null) ...[
            _gluedBase(memory),
            const SizedBox(height: 12),
          ] else if (instructions && i > 0) ...[
            _freeBase(i, i < bases.length ? bases[i] : null, memory),
            const SizedBox(height: 12),
          ] else if (memory['base'] != null) ...[
            _field(
              'base-$side-$i',
              'Endereço inicial (ex.: 0x40000000)',
              ['memory', side, i, 'base'],
              helper:
                  'O Tools reajusta o que depende dele e recusa sobreposição.',
            ),
            const SizedBox(height: 12),
          ],
          // Os dois lados da SDRAM dividida se escrevem num lugar só.
          if (split != null && (instructions ? i == split.index : i == 0))
            Text(
              'Tamanho: ${memory['size']}. Mude em Divisão da SDRAM, abaixo.',
              key: ValueKey('split-note-$side'),
            )
          else
            _size(side, i, '${memory['type']}'),
        ],
      if (instructions) ..._more(context, list.length),
    ];
  }

  /// O botão de mais uma memória de instruções e os limites de ter várias. Só
  /// em projeto de placa, e com um Tools que as aceite.
  List<Widget> _more(BuildContext context, int count) {
    if (!hasBoard || board == null) return const [];
    final small = Theme.of(context).textTheme.bodySmall;
    final supported = several == SeveralMemories.supported;
    final possible = canAddInstructionMemory(pending.current);
    Widget note(String text) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(text, style: small),
    );
    return [
      if (supported) ...[
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const ValueKey('add-instruction-memory'),
            onPressed: possible
                ? () {
                    addInstructionMemory(pending, board!);
                    onChanged();
                  }
                : null,
            icon: const Icon(Icons.add),
            label: const Text('memória de instruções'),
          ),
        ),
        if (!possible)
          note(
            'Para ter mais de uma, a primeira precisa ser simulada, FLASH NOR '
            'ou SDRAM, e os dados não podem estar dentro do Core.',
          ),
      ],
      if (several == SeveralMemories.oldBase)
        note(
          'A cópia da Platform deste projeto ainda não tem o decodificador '
          'que várias memórias de instruções pedem.',
        ),
      if (count > 1) note(_severalLimits),
    ];
  }

  Widget _title(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );

  @override
  Widget build(BuildContext context) {
    const boot = <Object>['memory', 'boot', 'size'];
    final bootSize = valueAt(pending.current, boot);
    // O barramento vai até o XLEN da base do núcleo: 64 em RV64.
    final xlen = valueAt(pending.current, ['core', 'type']) == 64 ? 64 : 32;
    // Uma troca de tipo muda outros campos, que precisam nascer de novo.
    final types = [
      for (final memory in instructionMemories(pending.current)) memory['type'],
      valueAt(pending.current, ['memory', 'data', 0, 'type']),
    ].join(',');
    final split = board == null ? null : sdramSplit(pending.current, board!);
    // Numa janela larga, instruções à esquerda e dados à direita.
    final left = <Widget>[
      _title(context, 'Barramento de endereços (addr_t)'),
      TextFormField(
        key: const ValueKey('address-bits'),
        initialValue: '${pending.current['address_bits'] ?? 32}',
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: 'Largura do endereço, em bits',
          helperText:
              'De 16 até $xlen, o XLEN da base. Menor que $xlen, o núcleo '
              'precisa de AccessFaults.',
        ),
        autovalidateMode: AutovalidateMode.always,
        validator: (text) {
          final bits = int.tryParse(text?.trim() ?? '');
          return bits != null && bits >= 16 && bits <= xlen
              ? null
              : 'Use um número de 16 a $xlen.';
        },
        onChanged: (text) {
          final bits = int.tryParse(text.trim());
          if (bits == null) return;
          // 32 é o padrão: não precisa ser escrito.
          if (bits == 32 && pending.savedAt(['address_bits']) == null) {
            pending.delete(['address_bits']);
            onChanged();
          } else {
            _set(['address_bits'], bits);
          }
        },
      ),
      if (bootSize != null) ...[
        _title(context, 'Memória de inicialização (BOOT_MEMORY)'),
        DropdownButtonFormField<String>(
          key: const ValueKey('boot-size'),
          initialValue: '$bootSize',
          decoration: const InputDecoration(
            labelText: 'Tamanho',
            helperText:
                'Fica na memória interna da FPGA: o que não couber é recusado '
                'em Conferir. A primeira memória de instruções vem colada nela.',
            helperMaxLines: 3,
          ),
          items: [
            for (final size in {..._bootSizes, '$bootSize'})
              DropdownMenuItem(value: size, child: Text(size)),
          ],
          onChanged: _bootSize,
        ),
      ],
      ..._side(
        context,
        'instructions',
        'Memória de instruções (ROM)',
        'instruções',
        split,
        banks: hasBoard ? _banks() : null,
      ),
    ];
    return Column(
      key: ValueKey(
        'memory-form-$revision-$types-$bootSize-'
        '${valueAt(pending.current, _romBase)}',
      ),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SideBySide(
          left: left,
          right: _side(
            context,
            'data',
            'Memória de dados (RAM)',
            'dados',
            split,
          ),
        ),
        if (split != null)
          SdramSplitCard(pending: pending, board: board!, onChanged: onChanged),
      ],
    );
  }
}
