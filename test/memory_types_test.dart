import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/memory_types.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/tools/models.dart';

import 'support.dart';

BoardInfo _board(String name) =>
    BaseDescription(fixtureData('describe')).board(name)!;

PendingDocument _document() => PendingDocument(
  deepCopy(fixtureData('show')['document']) as Map<String, dynamic>,
);

Map<dynamic, dynamic> _side(PendingDocument pending, String side) =>
    valueAt(pending.current, ['memory', side, 0])! as Map;

Object? _clock(PendingDocument pending) =>
    valueAt(pending.current, ['clocks', 'mem']);

void main() {
  test('cada placa oferece o que tem', () {
    expect(memoryTypes(_board('de2-115'), 'instructions'), [
      'emulated',
      'onchip',
      'flash',
      'sdram',
    ]);
    expect(memoryTypes(_board('de2-115'), 'data'), [
      'emulated',
      'onchip',
      'sdram',
      'sram',
    ]);
    expect(memoryTypes(_board('de10-nano'), 'data'), ['emulated', 'onchip']);
  });

  test('sem o relógio da placa não há memória externa', () {
    final board = _board('de0-cv');
    final json = deepCopy(board.json) as Map<String, dynamic>;
    ((json['defaults'] as Map)['clocks'] as Map).remove('mem');
    expect(memoryTypes(BoardInfo(json), 'data'), ['emulated', 'onchip']);
  });

  test('dados da SDRAM para a SRAM: o tamanho cabe e o relógio fica', () {
    final pending = _document();
    // A capacidade da SRAM vem do arquivo do chip, e o tamanho cabe nela.
    final chips = tempDir(addTearDown);
    File('${chips.path}/IS61WV102416BLL-10.yaml')
        .writeAsStringSync('organization: {words: 1048576, width: 16}\n');
    final board = boardWithChipSizes(_board('de2-115'), chips.path);
    setMemoryType(pending, board, 'data', 'sram');
    final data = _side(pending, 'data');
    expect(data['type'], 'sram');
    expect(data['size'], '2M');
    expect(data['cache'], isNotNull);
    expect(_clock(pending), {'mhz': 100});
    // O relógio vai no pedido, senão o Tools o tira junto da SDRAM.
    expect(
      pending.changes.map((c) => c.path.join('.')),
      contains('clocks.mem'),
    );
  });

  test('sem memória externa o relógio sai', () {
    final pending = _document();
    setMemoryType(pending, _board('de0-cv'), 'data', 'emulated');
    final data = _side(pending, 'data');
    expect(data['on_bus'], isTrue);
    expect(data['size'], isNot('64M'));
    expect(_clock(pending), isNull);
  });

  test('os blocos diretos não têm cache, latência nem barramento', () {
    final pending = _document();
    setMemoryType(pending, _board('de0-cv'), 'instructions', 'onchip');
    final instructions = _side(pending, 'instructions');
    expect(instructions['on_bus'], isFalse);
    for (final field in ['cache', 'latency', 'sector_bytes']) {
      expect(instructions.containsKey(field), isFalse, reason: field);
    }
    expect(_side(pending, 'data')['on_bus'], isTrue);
  });

  test('as duas na SDRAM dividem o chip', () {
    final pending = _document();
    setMemoryType(pending, _board('de0-cv'), 'instructions', 'sdram');
    // Dados no começo do chip, instruções no topo; juntos, o chip menos a BOOT.
    expect(_side(pending, 'instructions')['offset'], '0x03C01000');
    expect(_side(pending, 'instructions')['size'], '4092K');
    expect(_side(pending, 'data')['offset'], 0);
    expect(_side(pending, 'data')['size'], '60M');
  });

  test('voltar ao tipo salvo não deixa alteração', () {
    final board = _board('de2-115');
    final pending = _document();
    setMemoryType(pending, board, 'instructions', 'sdram');
    setMemoryType(pending, board, 'data', 'sram');
    setMemoryType(pending, board, 'instructions', 'onchip');
    setMemoryType(pending, board, 'instructions', 'emulated');
    setMemoryType(pending, board, 'data', 'sdram');
    expect(pending.dirty, isFalse);
  });

  test('o tamanho dado ao outro lado continua', () {
    final pending = _document();
    pending.set(['memory', 'instructions', 0, 'size'], '64K');
    setMemoryType(pending, _board('de0-cv'), 'data', 'onchip');
    expect(_side(pending, 'instructions')['size'], '64K');
  });
}
