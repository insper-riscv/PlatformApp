/// O que a placa tem, em etiquetas, a partir do que o `describe` informa.
library;

import 'package:material_ui/material_ui.dart';

import '../tools/models.dart';

/// Uma etiqueta: o texto, o ícone e os sinais da placa que ela representa.
typedef _Tag = ({String label, IconData icon, String detail});

const _ioNames = {
  'leds': ('LEDs', Icons.lightbulb_outline),
  'leds_green': ('LEDs verdes', Icons.lightbulb_outline),
  'switches': ('Chaves', Icons.toggle_on_outlined),
  'keys': ('Botões', Icons.radio_button_checked),
  'display': ('Displays de 7 segmentos', Icons.pin_outlined),
  'gpio': ('GPIO', Icons.settings_input_component),
  'clock_extra': ('Clocks extras', Icons.schedule),
  'ex_io': ('EX_IO', Icons.settings_input_component),
  'hsmc': ('HSMC', Icons.cable),
};

const _memoryNames = {
  'sdram': 'SDRAM',
  'sram': 'SRAM',
  'nor': 'FLASH NOR',
  'serial_flash': 'FLASH serial',
  'onchip_flash': 'FLASH interna',
};

/// As interfaces pelo `kind` da oferta.
const _kindNames = {
  'ps2': ('PS/2', Icons.keyboard_outlined),
  'sd_native': ('Cartão SD', Icons.sd_card_outlined),
  'i2c': ('I²C', Icons.device_hub),
  'spi': ('SPI', Icons.device_hub),
  'uart': ('Serial (UART)', Icons.cable),
  'adc': ('ADC', Icons.show_chart),
  'adxl345': ('Acelerômetro', Icons.screen_rotation_outlined),
  'ir': ('Infravermelho', Icons.settings_remote_outlined),
  'lcd': ('LCD', Icons.text_fields),
  'usb': ('USB', Icons.usb),
  'audio': ('Áudio', Icons.volume_up_outlined),
  'hdmi_audio': ('Áudio HDMI', Icons.volume_up_outlined),
  'eth': ('Ethernet', Icons.lan_outlined),
  'tv': ('Entrada de TV', Icons.tv),
};

/// Já aparecem como entradas e saídas ou como vídeo.
const _shownElsewhere = {'gpio', 'seg_display', 'video', 'hdmi'};

/// `18480` vira `18.480`.
String _thousands(int value) =>
    '$value'.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]}.');

String _bytes(int value) {
  if (value >= 1 << 20) return '${value >> 20} MB';
  return '${(value / 1024).round()} KB';
}

class BoardTags extends StatelessWidget {
  const BoardTags({super.key, required this.board});

  final BoardInfo board;

  List<_Tag> _chip() {
    final resources = board.json['resources'];
    final logic = resources is Map ? resources['logic'] : null;
    final ram = resources is Map ? resources['block_ram'] : null;
    return [
      (label: board.family, icon: Icons.memory, detail: 'Família da FPGA'),
      (label: board.device, icon: Icons.developer_board, detail: 'Chip'),
      if (logic is Map && logic['total'] is int)
        (
          label:
              '${_thousands(logic['total'] as int)} '
              '${'${logic['unit']}'.toUpperCase()}s',
          icon: Icons.grid_view,
          detail: 'Lógica programável',
        ),
      if (ram is Map && ram['blocks'] is int && ram['bits_per_block'] is int)
        (
          label:
              'RAM interna '
              '${_bytes((ram['blocks'] as int) * (ram['bits_per_block'] as int) ~/ 8)}',
          icon: Icons.storage,
          detail: '${ram['blocks']} blocos ${'${ram['kind']}'.toUpperCase()}',
        ),
    ];
  }

  List<_Tag> _io() => [
    for (final e in board.io.entries)
      if (e.value case final Map<dynamic, dynamic> io when io['count'] != null)
        (
          label: '${_ioNames[e.key]?.$1 ?? e.key}: ${io['count']}',
          icon: _ioNames[e.key]?.$2 ?? Icons.cable,
          detail: (io['signals'] as List? ?? const []).join(', '),
        ),
  ];

  List<_Tag> _memories() => [
    for (final e in board.memories.entries)
      (
        label: [
          _memoryNames[e.key] ?? e.key,
          if (e.value case {'bytes': final int size}) _bytes(size),
        ].join(' '),
        icon: Icons.sd_storage_outlined,
        detail: switch (e.value) {
          {'chip': final Object chip} => '$chip',
          _ => '',
        },
      ),
  ];

  List<_Tag> _interfaces() {
    final signals = <String, List<String>>{};
    final count = <String, int>{};
    for (final offer in board.peripherals) {
      final kind = offer.kind;
      if (kind == null || _shownElsewhere.contains(kind)) continue;
      count[kind] = (count[kind] ?? 0) + 1;
      (signals[kind] ??= []).add('${offer.name}: ${offer.signals.join(', ')}');
    }
    final video = board.video;
    return [
      if (video != null)
        (
          label: '${video['kind']}'.toUpperCase(),
          icon: Icons.monitor,
          detail: (video['modes'] as List? ?? const []).join(', '),
        ),
      for (final kind in count.keys)
        (
          label:
              '${_kindNames[kind]?.$1 ?? kind}'
              '${count[kind]! > 1 ? ' ×${count[kind]}' : ''}',
          icon: _kindNames[kind]?.$2 ?? Icons.extension_outlined,
          detail: signals[kind]!.join('\n'),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final groups = {
      'FPGA': _chip(),
      'Entradas e saídas': _io(),
      'Memória': _memories(),
      'Interfaces': _interfaces(),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final group in groups.entries)
          if (group.value.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 6),
              child: Text(group.key, style: theme.textTheme.labelLarge),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final tag in group.value)
                  Tooltip(
                    message: tag.detail,
                    child: Chip(
                      avatar: Icon(tag.icon, size: 18),
                      label: Text(tag.label),
                    ),
                  ),
              ],
            ),
          ],
      ],
    );
  }
}
