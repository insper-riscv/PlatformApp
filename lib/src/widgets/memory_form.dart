/// A página de memória: o barramento de endereços, a memória de
/// inicialização e as memórias de instruções e de dados, com o tipo de cada
/// uma e as caches. Os valores vêm do `platform.yaml` e quem confere é o
/// Tools.
library;

import 'package:material_ui/material_ui.dart';

import '../memory_types.dart';
import '../tools/changes.dart';
import '../tools/models.dart';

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

/// Nome e o que significa, por `type` do `platform.yaml`.
const _types = {
  'emulated': (
    'Emulada em blocos da FPGA',
    'Fica nos blocos de RAM da FPGA, no barramento, como se fosse um chip.',
  ),
  'onchip': (
    'Blocos da FPGA, dentro do Core',
    'O núcleo lê os blocos de RAM da FPGA pela própria porta, sem cache.',
  ),
  'flash': ('FLASH NOR da placa', 'O programa fica no chip de FLASH.'),
  'sdram': ('SDRAM da placa', 'O chip de SDRAM da placa.'),
  'sram': ('SRAM da placa', 'O chip de SRAM da placa.'),
};

class MemoryForm extends StatelessWidget {
  const MemoryForm({
    super.key,
    required this.pending,
    required this.onChanged,
    required this.hasBoard,
    this.board,
    this.revision = 0,
  });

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

  Widget _type(BuildContext context, String side, int index, String type) {
    // A troca de tipo vale para a única memória de cada lado.
    final offered = board == null || index > 0
        ? <String>[]
        : memoryTypes(board!, side);
    final shown = {...offered, type};
    final text = _types[type]?.$2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final name in shown)
              ChoiceChip(
                key: ValueKey('type-$side-$name'),
                avatar: const Icon(Icons.sd_storage_outlined, size: 18),
                label: Text(_types[name]?.$1 ?? name),
                // A marca cobriria o ícone.
                showCheckmark: false,
                selected: name == type,
                onSelected: offered.isEmpty
                    ? null
                    : (_) {
                        setMemoryType(pending, board!, side, name);
                        onChanged();
                      },
              ),
          ],
        ),
        if (text != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 8),
            child: Text(text, style: Theme.of(context).textTheme.bodySmall),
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
        onChanged();
      },
    );
  }

  /// Muda o tamanho da BOOT. Ela começa em zero, então a ROM que ficaria por
  /// baixo vai para depois dela, e a RAM para depois da ROM.
  void _bootSize(String? size) {
    final bytes = parseBytes(size);
    if (bytes == null) return;
    const boot = <Object>['memory', 'boot', 'size'];
    const rom = <Object>['memory', 'instructions', 0, 'base'];
    const ram = <Object>['memory', 'data', 0, 'base'];
    final before = parseBytes(valueAt(pending.current, boot));
    final current = parseBytes(valueAt(pending.current, rom));
    pending.set(boot, size);
    final saved = parseBytes(pending.savedAt(rom));
    if (current != null && saved != null) {
      // Uma ROM que só estava ali por causa da BOOT volta com ela.
      final followed = current == before;
      final lowest = followed ? saved : current;
      final next = bytes > lowest ? bytes : lowest;
      if (next != current) pending.set(rom, _address(next));
      final romSize = parseBytes(
        valueAt(pending.current, ['memory', 'instructions', 0, 'size']),
      );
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
    String name, {
    Widget? banks,
  }) {
    final list = valueAt(pending.current, ['memory', side]);
    if (list is! List) return const [];
    final first = list.firstOrNull;
    return [
      _title(context, title),
      // O que vale para o lado inteiro vem antes das memórias. A cache é a da
      // primeira, e só existe para uma memória no barramento.
      ?banks,
      if (hasBoard && first is Map && first['type'] != 'onchip')
        _cache(side, 0, name),
      for (var i = 0; i < list.length; i++)
        if (list[i] case final Map<dynamic, dynamic> memory) ...[
          if (list.length > 1) _title(context, 'Memória ${i + 1}'),
          if (memory['type'] != null)
            _type(context, side, i, '${memory['type']}'),
          if (memory['base'] != null) ...[
            _field(
              'base-$side-$i',
              'Endereço inicial (ex.: 0x40000000)',
              ['memory', side, i, 'base'],
              helper:
                  'O Tools reajusta o que depende dele e recusa sobreposição.',
            ),
            const SizedBox(height: 12),
          ],
          _field('size-$side-$i', 'Tamanho (ex.: 64K)', [
            'memory',
            side,
            i,
            'size',
          ]),
        ],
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
      for (final side in memorySides)
        valueAt(pending.current, ['memory', side, 0, 'type']),
    ].join(',');
    return Column(
      key: ValueKey('memory-form-$revision-$types-$bootSize'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
                  'em Conferir. Se cobrir a ROM, ela vai para depois da BOOT.',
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
          banks: hasBoard ? _banks() : null,
        ),
        ..._side(context, 'data', 'Memória de dados (RAM)', 'dados'),
      ],
    );
  }
}
