import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/memory_types.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/tools/models.dart';

import 'support.dart';

BoardInfo _board([String name = 'de0-cv']) =>
    BaseDescription(fixtureData('describe')).board(name)!;

PendingDocument _document() => PendingDocument(
  deepCopy(fixtureData('show')['document']) as Map<String, dynamic>,
);

Map<dynamic, dynamic> _at(PendingDocument pending, String side) =>
    valueAt(pending.current, ['memory', side, 0])! as Map;

Object? _cache(PendingDocument pending, String side) =>
    _at(pending, side)['cache'];

void main() {
  group('padrões de um projeto novo', () {
    for (final name in ['de0-cv', 'de2-115', 'de0-nano', 'de10-lite']) {
      test('$name: no Core, em blocos de RAM, sem cache, BOOT de 2K e A/B', () {
        final pending = _document();
        applyNewProjectDefaults(pending, _board(name));
        for (final side in memorySides) {
          final memory = _at(pending, side);
          expect(memory['type'], 'onchip', reason: side);
          expect(memory.containsKey('storage'), isFalse, reason: side);
          expect(memory.containsKey('cache'), isFalse, reason: side);
          expect(memory['on_bus'], isFalse, reason: side);
          expect(cacheWanted(pending, side), isFalse, reason: side);
        }
        expect(valueAt(pending.current, ['memory', 'boot', 'size']), '2K');
        expect(valueAt(pending.current, ['instr_banks', 'banks']), isNotNull);
        // A primeira de instruções fica colada na BOOT, no setor dos bancos.
        expect(_at(pending, 'instructions')['base'], '0x00001000');
        expect(valueAt(pending.current, ['clocks', 'mem']), isNull);
      });
    }

    test('os tamanhos seguem os blocos de RAM da placa', () {
      final big = _document();
      applyNewProjectDefaults(big, _board('de0-cv'));
      final small = _document();
      applyNewProjectDefaults(small, _board('de0-nano'));
      expect(_at(big, 'instructions')['size'], '32K');
      expect(_at(small, 'instructions')['size'], '16K');
      expect(_at(small, 'data')['size'], '16K');
    });

    test('ligar a cache depois usa o valor que o Tools deu', () {
      final pending = _document();
      applyNewProjectDefaults(pending, _board());
      setMemoryType(pending, _board(), 'data', 'sdram');
      expect(_cache(pending, 'data'), isNull);
      setCache(pending, 'data', 0, true);
      expect(_cache(pending, 'data'), {'size_bits': 32768});
    });
  });
}
