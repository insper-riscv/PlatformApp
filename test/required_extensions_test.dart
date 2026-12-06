import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/required_extensions.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/tools/models.dart';
import 'package:platform_app/src/widgets/core_picker.dart';

import 'support.dart';

/// Um documento com [extensions] no núcleo e as memórias dadas.
Map<String, dynamic> _document({
  List<String> extensions = const [],
  List<Map<String, dynamic>> instructions = const [],
  List<Map<String, dynamic>> data = const [],
  int? addressBits,
}) => {
  'core': {'type': 32, 'base': 'I', 'extensions': extensions},
  'memory': {'instructions': instructions, 'data': data},
  'address_bits': ?addressBits,
};

List<String> _extensions(PendingDocument pending) => [
  for (final e in pending.current['core']['extensions'] as List) '$e',
];

void main() {
  group('o que a plataforma obriga o núcleo a ter', () {
    test('memória de instruções interna, sem cache, não pede nada', () {
      final document = _document(
        instructions: [
          {'type': 'onchip', 'size': '32K', 'on_bus': false},
        ],
        data: [
          {'type': 'onchip', 'size': '32K', 'on_bus': false},
        ],
      );
      expect(fetchSources(document), isEmpty);
      expect(requiredExtensions(document), isEmpty);
    });

    test('memória de instruções no barramento pede o Zifencei', () {
      final document = _document(
        instructions: [
          {'type': 'sdram', 'size': '4M', 'on_bus': true},
        ],
      );
      expect(fetchSources(document), ['a memória de instruções no barramento']);
      expect(requiredExtensions(document).keys, ['Zifencei']);
    });

    test('a cache de instruções pede o Zifencei', () {
      final document = _document(
        instructions: [
          {
            'type': 'onchip',
            'size': '32K',
            'on_bus': false,
            'cache': {'size_bits': 32768},
          },
        ],
      );
      expect(fetchSources(document), ['a cache de instruções']);
      expect(requiredExtensions(document).keys, ['Zifencei']);
    });

    test('a RAM com fetch pede o Zifencei', () {
      final document = _document(
        data: [
          {'type': 'sdram', 'size': '64M', 'on_bus': true, 'fetch': true},
        ],
      );
      expect(fetchSources(document), [
        'uma RAM que a busca de instruções alcança',
      ]);
    });

    test('só a cache de dados não pede o Zifencei', () {
      final document = _document(
        instructions: [
          {'type': 'onchip', 'size': '32K', 'on_bus': false},
        ],
        data: [
          {
            'type': 'sdram',
            'size': '64M',
            'on_bus': true,
            'cache': {'size_bits': 32768},
          },
        ],
      );
      expect(requiredExtensions(document), isEmpty);
    });

    test('o endereço estreito continua pedindo o AccessFaults', () {
      final document = _document(addressBits: 24);
      expect(requiredExtensions(document).keys, ['AccessFaults']);
    });
  });

  group('syncRequiredExtensions', () {
    test(
      'liga o Zifencei quando a memória de instruções vai ao barramento',
      () {
        final pending = PendingDocument(
          _document(
            extensions: ['Zicsr'],
            instructions: [
              {'type': 'sdram', 'size': '4M', 'on_bus': true},
            ],
          ),
        );
        syncRequiredExtensions(pending);
        expect(_extensions(pending), ['Zicsr', 'Zifencei']);
      },
    );

    test('o AccessFaults leva o Zicsr junto', () {
      final pending = PendingDocument(_document(addressBits: 24));
      syncRequiredExtensions(pending);
      expect(_extensions(pending), ['Zicsr', 'AccessFaults']);
    });

    test('não repete o que já está, em qualquer caixa', () {
      final pending = PendingDocument(
        _document(
          extensions: ['zifencei'],
          instructions: [
            {'type': 'sdram', 'size': '4M', 'on_bus': true},
          ],
        ),
      );
      syncRequiredExtensions(pending);
      expect(pending.dirty, isFalse);
      expect(_extensions(pending), ['zifencei']);
    });

    test('nada obrigatório não mexe no documento', () {
      final pending = PendingDocument(
        _document(
          instructions: [
            {'type': 'onchip', 'size': '32K', 'on_bus': false},
          ],
        ),
      );
      syncRequiredExtensions(pending);
      expect(pending.dirty, isFalse);
    });

    test('o que deixou de ser obrigatório continua ligado', () {
      final pending = PendingDocument(
        _document(
          instructions: [
            {'type': 'sdram', 'size': '4M', 'on_bus': true},
          ],
        ),
      );
      syncRequiredExtensions(pending);
      pending.set(['memory', 'instructions', 0, 'on_bus'], false);
      syncRequiredExtensions(pending);
      expect(_extensions(pending), contains('Zifencei'));
      expect(requiredExtensions(pending.current), isEmpty);
    });
  });

  testWidgets('o Zifencei obrigatório aparece ligado e travado', (
    tester,
  ) async {
    final profiles = BaseDescription(fixtureData('describe')).profiles;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CorePicker(
              profiles: profiles,
              base: 'rv32i',
              selected: const {},
              required: const {
                'Zifencei': 'a memória de instruções no barramento',
              },
              onChanged: (_, _) {},
            ),
          ),
        ),
      ),
    );
    final chip = tester.widget<FilterChip>(
      find.byKey(const ValueKey('core-Zifencei')),
    );
    expect(chip.selected, isTrue);
    expect(chip.onSelected, isNull);
  });
}
