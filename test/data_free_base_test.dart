import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/diagram.dart';
import 'package:platform_app/src/memory_types.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/tools/models.dart';
import 'package:platform_app/src/widgets/memory_form.dart';

import 'support.dart';

/// O `describe` de um Tools que traz os limites das memórias de dados livres.
Map<String, dynamic> _describeJson({bool free = true}) {
  final json = deepCopy(fixtureData('describe')) as Map<String, dynamic>;
  (json['limits'] as Map<String, dynamic>)
    ..['data_free_base'] = free
    ..['data_holes'] = free;
  return json;
}

BoardInfo _board([String name = 'de2-115']) =>
    BaseDescription(_describeJson()).board(name)!;

/// Um arquivo da DE2-115: SDRAM de dados no byte 0 do chip e a SRAM mais
/// acima, com buraco entre as duas.
Map<String, dynamic> _holeDocument() {
  final document =
      deepCopy(fixtureData('show')['document']) as Map<String, dynamic>;
  (document['memory'] as Map<String, dynamic>)['data'] = [
    {
      'type': 'sdram',
      'base': '0x40000000',
      'size': '64K',
      'offset': 0,
      'on_bus': true,
      'cache': {'size_bits': 32768},
    },
    {'type': 'sram', 'base': '0x44000000', 'size': '64K', 'on_bus': true},
  ];
  return document;
}

/// O `platform show` desse arquivo como o Tools 1.64 o responde.
PlatformView _holeView() {
  final json = deepCopy(fixtureData('show')) as Map<String, dynamic>;
  json['document'] = _holeDocument();
  json['resolved'] = {
    ...json['resolved'] as Map<String, dynamic>,
    'memories': [
      {
        'side': 'instructions',
        'index': 0,
        'type': 'emulated',
        'base': '0x00001000',
        'end': '0x00020000',
        'size_bytes': 126976,
        'on_bus': true,
      },
      {
        'side': 'data',
        'index': 0,
        'type': 'sdram',
        'base': '0x40000000',
        'end': '0x40010000',
        'size_bytes': 65536,
        'on_bus': true,
      },
      {
        'side': 'data',
        'index': 1,
        'type': 'sram',
        'base': '0x44000000',
        'end': '0x44010000',
        'size_bytes': 65536,
        'on_bus': true,
      },
    ],
    'holes': {
      'instructions': <Object>[],
      'data': [
        {'base': '0x40010000', 'size_bytes': 0x44000000 - 0x40010000},
      ],
    },
    'data_roles': {'host_words_and_stack': 1, 'cache': 0, 'fetch': 0},
  };
  return PlatformView(json);
}

/// Dois arquivos de DE0-CV: dados na SDRAM e uma memória simulada logo depois.
PendingDocument _twoData({bool free = true}) {
  final pending = PendingDocument(
    deepCopy(fixtureData('show')['document']) as Map<String, dynamic>,
  )..freeDataBase = free;
  addMemory(pending, _board('de0-cv'), 'data');
  return pending;
}

Map<dynamic, dynamic> _at(PendingDocument pending, int i) =>
    valueAt(pending.current, ['memory', 'data', i])! as Map;

Future<void> _show(
  WidgetTester tester,
  PendingDocument pending, {
  bool free = true,
  PlatformView? resolved,
  String board = 'de0-cv',
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: StatefulBuilder(
        builder: (context, setState) => SingleChildScrollView(
          child: MemoryForm(
            pending: pending,
            onChanged: () => setState(() {}),
            hasBoard: true,
            board: _board(board),
            onchipWithBus: true,
            freeDataBase: free,
            resolved: resolved,
          ),
        ),
      ),
    ),
  ),
);

Future<void> _type(WidgetTester tester, Key key, String text) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.enterText(find.byKey(key), text);
  await tester.pump();
}

void main() {
  group('o describe e o platform show', () {
    test('sem os limits, os dados continuam contíguos', () {
      final old = BaseDescription(_describeJson(free: false));
      expect(old.dataFreeBase, isFalse);
      expect(old.dataHoles, isFalse);
      final now = BaseDescription(_describeJson());
      expect(now.dataFreeBase, isTrue);
      expect(now.dataHoles, isTrue);
    });

    test('lê as memórias, os buracos e os papéis resolvidos', () {
      final view = _holeView();
      expect(view.memories.map((m) => (m.side, m.index, m.type)), [
        ('instructions', 0, 'emulated'),
        ('data', 0, 'sdram'),
        ('data', 1, 'sram'),
      ]);
      expect(view.memories.last.base, 0x44000000);
      expect(view.memories.last.end, 0x44010000);
      expect(view.holes('data').single.base, 0x40010000);
      expect(view.holes('data').single.end, 0x44000000);
      expect(view.holes('instructions'), isEmpty);
      expect(view.dataRoles!.hostWordsAndStack, 1);
      expect(view.dataRoles!.cache, 0);
      expect(view.dataRoles!.fetch, 0);
    });

    test('um Tools antigo não traz nada disso', () {
      final data = deepCopy(fixtureData('show')) as Map<String, dynamic>;
      withoutResolvedMemories(data);
      final view = PlatformView(data);
      expect(view.memories, isEmpty);
      expect(view.holes('data'), isEmpty);
      expect(view.dataRoles, isNull);
    });
  });

  group('o mapa calculado do documento', () {
    test('a primeira de dados sem base começa em 0x40000000', () {
      final document = _holeDocument();
      ((document['memory'] as Map)['data'] as List).first.remove('base');
      expect(memoryBases(document, 'data'), [null, 0x44000000]);
      expect(memoryBases(document, 'data', dataDefault: true), [
        0x40000000,
        0x44000000,
      ]);
    });

    test('instruções que passam de 0x40000000 empurram para o próximo MiB', () {
      final document = _holeDocument();
      (document['memory'] as Map)['instructions'] = [
        {'type': 'sdram', 'base': '0x3FF00000', 'size': '2M', 'on_bus': true},
      ];
      expect(defaultDataBase(document), 0x40100000);
    });

    test(
      'o buraco sai do fim de uma ao começo da outra, em qualquer ordem',
      () {
        final document = _holeDocument();
        final list = (document['memory'] as Map)['data'] as List;
        final slots = memorySlots({
          'memory': {'data': list.reversed.toList()},
        }, 'data');
        final holes = holesBetween(slots);
        expect(holes, hasLength(1));
        expect(addressText(holes.single.base), '0x40010000');
        expect(addressText(holes.single.end), '0x44000000');
        // Coladas ou sobrepostas não deixam buraco.
        expect(
          holesBetween(const [
            MemorySlot(0, 'a', 0x1000, 0x1000),
            MemorySlot(1, 'b', 0x2000, 0x1000),
          ]),
          isEmpty,
        );
      },
    );

    test('os papéis calculados: maior endereço, cache e fetch', () {
      final document = _holeDocument();
      final slots = memorySlots(document, 'data');
      final roles = computedDataRoles(document, slots);
      expect(roles.hostWordsAndStack, 1);
      expect(roles.cache, 0);
      expect(roles.fetch, isNull);
    });
  });

  group('a página de memória com data_free_base', () {
    testWidgets('cada memória de dados tem o campo de endereço', (
      tester,
    ) async {
      final pending = _twoData();
      await _show(tester, pending);
      expect(find.byKey(const ValueKey('base-data-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('base-data-1')), findsOneWidget);
      expect(
        find.textContaining(
          'Endereço inicial (vazio: logo depois da anterior)',
        ),
        findsWidgets,
      );
      // Vazio segue a anterior: o app diz onde ela cai.
      expect(
        find.textContaining('Começa em 0x44000000.', findRichText: true),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('hole-data-1')), findsNothing);
    });

    testWidgets('escrever o endereço informa o buraco e o mapa', (
      tester,
    ) async {
      final pending = _twoData();
      await _show(tester, pending);
      await _type(tester, const ValueKey('base-data-1'), '0x48000000');
      expect(_at(pending, 1)['base'], '0x48000000');
      expect(find.byKey(const ValueKey('hole-data-1')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('hole-data-1')),
          matching: find.textContaining(
            'Buraco de 0x44000000 a 0x48000000: lê zero e descarta escritas, '
            'sem recusa.',
          ),
        ),
        findsOneWidget,
      );
      final map = find.byKey(const ValueKey('address-map-data'));
      expect(map, findsOneWidget);
      expect(
        find.descendant(
          of: map,
          matching: find.textContaining('0x44000000 a 0x48000000  (buraco'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('esvaziar o campo volta a seguir a anterior', (tester) async {
      final pending = _twoData();
      await _show(tester, pending);
      await _type(tester, const ValueKey('base-data-1'), '0x48000000');
      await _type(tester, const ValueKey('base-data-1'), '');
      expect(_at(pending, 1).containsKey('base'), isFalse);
      expect(find.byKey(const ValueKey('hole-data-1')), findsNothing);
      // Só a memória nova ficou nas alterações, sem a base.
      expect(pending.changes.every((c) => !c.path.contains('base')), isTrue);
    });

    testWidgets('o que foi escrito não volta nem some sozinho', (tester) async {
      final pending = _twoData();
      await _show(tester, pending);
      await _type(tester, const ValueKey('base-data-1'), '0x48000000');
      // Trocar o tipo e o tamanho reorganiza a lista e mantém o endereço.
      setMemoryType(pending, _board('de0-cv'), 'data', 'onchip', index: 1);
      expect(_at(pending, 1)['base'], '0x48000000');
      pending.set(['memory', 'data', 1, 'size'], '8K');
      arrange(pending, _board('de0-cv'));
      expect(_at(pending, 1)['base'], '0x48000000');
      // Quem esvazia o campo não o vê voltar numa troca de tipo.
      await _type(tester, const ValueKey('base-data-1'), '');
      setMemoryType(pending, _board('de0-cv'), 'data', 'emulated', index: 1);
      expect(_at(pending, 1).containsKey('base'), isFalse);
    });

    testWidgets('mostra os papéis e o mapa do Tools quando salvo', (
      tester,
    ) async {
      final view = _holeView();
      final pending = PendingDocument(view.document);
      await _show(tester, pending, resolved: view, board: 'de2-115');
      expect(
        find.textContaining(
          'Esta memória guarda stdout, tohost, fromhost e a '
          'pilha.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Esta memória tem a cache de dados; é lida pela '
          'busca de instruções (fetch).',
        ),
        findsOneWidget,
      );
      // O buraco vem do resolved.holes: 0x40010000 a 0x44000000.
      final hole = find.byKey(const ValueKey('hole-data-1'));
      expect(hole, findsOneWidget);
      expect(
        find.descendant(
          of: hole,
          matching: find.textContaining('0x40010000 a 0x44000000'),
        ),
        findsOneWidget,
      );
      // O mapa em ordem de endereço, com início e fim.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('address-map-data')),
          matching: find.textContaining(
            '0x40000000 a 0x40010000  Dados 1 (sdram, 64K)',
          ),
        ),
        findsOneWidget,
      );
      // Mexer no documento solta o resolvido: vale o que está na tela.
      pending.set(['memory', 'data', 1, 'base'], '0x50000000');
      await _show(tester, pending, resolved: view, board: 'de2-115');
      expect(
        find.textContaining('Buraco de 0x40010000 a 0x50000000'),
        findsWidgets,
      );
    });
  });

  group('sem data_free_base o comportamento é o de antes', () {
    testWidgets('só a primeira tem endereço, a outra segue a anterior', (
      tester,
    ) async {
      final pending = _twoData(free: false);
      await _show(tester, pending, free: false);
      expect(find.byKey(const ValueKey('base-data-1')), findsNothing);
      expect(find.byKey(const ValueKey('address-map-data')), findsNothing);
      expect(find.byKey(const ValueKey('hole-data-1')), findsNothing);
      expect(
        find.textContaining('logo depois da anterior.', findRichText: true),
        findsOneWidget,
      );
      expect(pending.freeDataBase, isFalse);
      // A base escrita na segunda some quando a lista é reorganizada.
      pending.set(['memory', 'data', 1, 'base'], '0x48000000');
      setMemoryType(pending, _board('de0-cv'), 'data', 'onchip', index: 1);
      expect(_at(pending, 1).containsKey('base'), isFalse);
    });
  });

  test('o diagrama mostra o fim de cada memória e o buraco', () {
    final view = _holeView();
    final d = buildTopDiagram(
      view.document,
      view.peripherals,
      memories: view.memories,
    );
    final boxes = {for (final b in d.boxes) b.label: b.sub};
    expect(boxes['Dados 1 (sdram)'], contains('0x40000000 a 0x40010000'));
    expect(boxes['Dados 2 (sram)'], contains('0x44000000 a 0x44010000'));
    expect(boxes['Buraco'], '0x40010000 a 0x44000000 · lê zero');
  });
}
