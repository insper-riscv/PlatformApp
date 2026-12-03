/// A página de memória: o barramento de endereços, a memória de
/// inicialização e as memórias de instruções e de dados com as caches. Os
/// valores vêm do `platform.yaml` e quem confere é o Tools.
library;

import 'package:material_ui/material_ui.dart';

import '../tools/changes.dart';

const _bootSizes = ['512', '1K', '2K', '4K', '8K', '16K'];

const _typeNames = {
  'emulated': 'FLASH emulada em M10K',
  'block_ram': 'RAM em blocos da FPGA',
  'sdram': 'SDRAM da placa',
  'sram': 'SRAM da placa',
  'nor': 'FLASH NOR da placa',
  'serial_flash': 'FLASH serial da placa',
  'onchip_flash': 'FLASH interna da FPGA',
};

class MemoryForm extends StatelessWidget {
  const MemoryForm({
    super.key,
    required this.pending,
    required this.onChanged,
    required this.hasBoard,
  });

  final PendingDocument pending;
  final VoidCallback onChanged;

  /// Os alvos sem placa não têm cache nem bancos na FLASH.
  final bool hasBoard;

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

  List<Widget> _side(
    BuildContext context,
    String side,
    String title,
    String name,
  ) {
    final list = valueAt(pending.current, ['memory', side]);
    if (list is! List) return const [];
    return [
      for (var i = 0; i < list.length; i++)
        if (list[i] case final Map<dynamic, dynamic> memory) ...[
          _title(context, list.length > 1 ? '$title ${i + 1}' : title),
          if (memory['type'] != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Chip(
                  avatar: const Icon(Icons.sd_storage_outlined, size: 18),
                  label: Text(
                    '${_typeNames[memory['type']] ?? memory['type']}',
                  ),
                ),
              ),
            ),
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
          if (hasBoard) _cache(side, i, name),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(context, 'Barramento de endereços (addr_t)'),
        TextFormField(
          key: const ValueKey('address-bits'),
          initialValue: '${pending.current['address_bits'] ?? 32}',
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Largura do endereço, em bits',
            helperText:
                'De 16 até 32. Menor que 32, o núcleo precisa de AccessFaults.',
          ),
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
            decoration: const InputDecoration(labelText: 'Tamanho'),
            items: [
              for (final size in {..._bootSizes, '$bootSize'})
                DropdownMenuItem(value: size, child: Text(size)),
            ],
            onChanged: (v) => _set(boot, v),
          ),
        ],
        ..._side(
          context,
          'instructions',
          'Memória de instruções (ROM)',
          'instruções',
        ),
        if (hasBoard) _banks(),
        ..._side(context, 'data', 'Memória de dados (RAM)', 'dados'),
      ],
    );
  }
}
