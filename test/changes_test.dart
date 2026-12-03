import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/tools/changes.dart';

import 'support.dart';

Map<String, dynamic> _doc() => {
  'core': {
    'type': 32,
    'extensions': ['M'],
  },
  'memory': {
    'data': [
      {
        'size': '64M',
        'cache': {'size_bits': 4096},
      },
    ],
  },
  'peripherals': {
    'UART': {'base': '0xC0000000'},
    'LEDR': {'kind': 'gpio'},
    'SW': {'kind': 'gpio'},
  },
};

void main() {
  test('a prévia local acompanha o documento que o Tools devolve', () {
    final pending = PendingDocument(
      fixtureData('show')['document'] as Map<String, dynamic>,
    );
    pending.set(['memory', 'data', 0, 'size'], '32M');
    pending.set(
      ['peripherals', 'TIMER0'],
      {'kind': 'timer', 'base': 'auto', 'size': 32},
    );
    pending.delete(['peripherals', 'LEDR']);
    final real = fixtureData('apply')['document'] as Map<String, dynamic>;
    final preview = pending.current;
    expect(valueAt(preview, ['memory']), valueAt(real, ['memory']));
    expect(
      (preview['peripherals'] as Map).keys,
      (real['peripherals'] as Map).keys,
    );
    // O endereço `auto` e as palavras reservadas são do Tools.
    expect(valueAt(preview, ['peripherals', 'TIMER0', 'base']), 'auto');
    expect(valueAt(real, ['peripherals', 'TIMER0', 'base']), startsWith('0x'));
  });

  test(
    'digitar num campo guarda uma operação só, e voltar ao salvo nenhuma',
    () {
      final pending = PendingDocument(_doc());
      for (final text in ['3', '32', '32M']) {
        pending.set(['memory', 'data', 0, 'size'], text);
      }
      expect(pending.changes.single.toJson()['value'], '32M');
      pending.set(['memory', 'data', 0, 'size'], '64M');
      expect(pending.dirty, isFalse);
      expect(pending.current, _doc());
    },
  );

  test('apagar, renomear na mesma posição e criar mapas no caminho', () {
    final pending = PendingDocument(_doc());
    expect(pending.rename(['peripherals', 'LEDR'], 'LEDS'), isTrue);
    expect((pending.current['peripherals'] as Map).keys, [
      'UART',
      'LEDS',
      'SW',
    ]);
    expect(pending.rename(['peripherals', 'LEDS'], 'SW'), isFalse);
    pending.delete(['peripherals', 'SW']);
    pending.delete(['peripherals', 'NAO_EXISTE']);
    pending.set(['io', 'video', 'mode'], '640x480@60');
    expect(pending.changes.map((c) => c.op), ['rename', 'delete', 'set']);
    expect(valueAt(pending.current, ['io', 'video', 'mode']), '640x480@60');
    expect(pending.savedAt(['peripherals', 'LEDR', 'kind']), 'gpio');
  });

  test('o texto de um campo mantém o tipo salvo', () {
    expect(parseFieldValue('32', '64M'), '32');
    expect(parseFieldValue('16384', 4096), 16384);
    expect(parseFieldValue('true', false), true);
    expect(parseFieldValue('0x80001000', null), '0x80001000');
    expect(parseFieldValue('[[0,1]]', 'solo'), [
      [0, 1],
    ]);
    expect(parseFieldValue('[[0,', 'solo'), '[[0,');
    expect(
      fieldText([
        [0, 1],
      ]),
      '[[0,1]]',
    );
  });
}
