import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/memory_types.dart';
import 'package:platform_app/src/required_extensions.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/tools/models.dart';
import 'package:platform_app/src/widgets/core_picker.dart';
import 'package:platform_app/src/widgets/memory_form.dart';

import 'support.dart';

const _add = ValueKey('add-instruction-memory');

BoardInfo _board([String name = 'de0-cv']) =>
    BaseDescription(fixtureData('describe')).board(name)!;

PendingDocument _document() => PendingDocument(
  deepCopy(fixtureData('show')['document']) as Map<String, dynamic>,
);

Map<dynamic, dynamic> _at(PendingDocument pending, String side, [int i = 0]) =>
    valueAt(pending.current, ['memory', side, i])! as Map;

List<Object?> _types(PendingDocument pending) => [
  for (final memory in instructionMemories(pending.current)) memory['type'],
];

Future<void> _show(
  WidgetTester tester,
  PendingDocument pending, {
  bool hasDecoder = true,
  bool hasBoard = true,
  BoardInfo? board,
  bool lutStorage = false,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: StatefulBuilder(
        builder: (context, setState) => SingleChildScrollView(
          child: MemoryForm(
            pending: pending,
            // Como o dono da página: liga o que a memória pede do núcleo.
            onChanged: () {
              syncRequiredExtensions(pending);
              setState(() {});
            },
            hasBoard: hasBoard,
            board: hasBoard ? board ?? _board() : null,
            hasDecoder: hasDecoder,
            lutStorage: lutStorage,
            onchipWithBus: true,
          ),
        ),
      ),
    ),
  ),
);

Future<void> _tap(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.tap(find.byKey(key));
  await tester.pump();
}

void main() {
  test('a memória nova vai sem base e tirá-la não deixa alteração', () {
    final pending = _document();
    addMemory(pending, _board(), 'instructions');
    expect(_at(pending, 'instructions', 1), {
      'type': 'emulated',
      'size': '16K',
      'on_bus': true,
    });
    // Depois da primeira: 4K de BOOT mais 124K de ROM.
    expect(instructionBases(pending.current), [0x1000, 0x20000]);
    expect(pending.changes.map((c) => c.toJson()), [
      {
        'op': 'set',
        'path': ['memory', 'instructions', 1],
        'value': _at(pending, 'instructions', 1),
      },
    ]);
    removeMemory(pending, _board(), 'instructions', 1);
    expect(_types(pending), ['emulated']);
    expect(pending.dirty, isFalse);
  });

  test('SDRAM com instruções e dados divide o chip, e volta ao tirar', () {
    final pending = _document();
    addMemory(pending, _board(), 'instructions');
    addMemory(pending, _board(), 'instructions');
    setMemoryType(pending, _board(), 'instructions', 'sdram', index: 2);
    expect(_types(pending), ['emulated', 'emulated', 'sdram']);
    // 4M do topo do chip para as instruções, menos o que vem antes no mapa.
    expect(_at(pending, 'instructions', 2)['offset'], '0x03C24000');
    expect(_at(pending, 'instructions', 2)['size'], '3952K');
    expect(_at(pending, 'instructions').containsKey('offset'), isFalse);
    expect(_at(pending, 'data')['offset'], 0);
    expect(_at(pending, 'data')['size'], '60M');
    expect(valueAt(pending.current, ['clocks', 'mem']), isNotNull);

    // Tirar a do meio sobe a da SDRAM, e o começo dela no chip acompanha.
    removeMemory(pending, _board(), 'instructions', 1);
    expect(_at(pending, 'instructions', 1)['offset'], '0x03C20000');
    expect(_at(pending, 'instructions', 1)['size'], '3968K');

    removeMemory(pending, _board(), 'instructions', 1);
    expect(_at(pending, 'data')['size'], '64M');
    expect(pending.dirty, isFalse);
  });

  test('trocar o tipo dos dados refaz a divisão da SDRAM', () {
    final pending = _document();
    addMemory(pending, _board(), 'instructions');
    setMemoryType(pending, _board(), 'instructions', 'sdram', index: 1);
    setMemoryType(pending, _board(), 'data', 'emulated');
    expect(_at(pending, 'instructions', 1).containsKey('offset'), isFalse);
    expect(_at(pending, 'data').containsKey('offset'), isFalse);
    // A SDRAM das instruções continua pedindo o relógio.
    expect(valueAt(pending.current, ['clocks', 'mem']), isNotNull);
    setMemoryType(pending, _board(), 'data', 'sdram');
    expect(_at(pending, 'instructions', 1)['offset'], isNotNull);
    expect(_at(pending, 'data')['offset'], 0);
    expect(_at(pending, 'data')['size'], '60M');
  });

  test('a divisão da SDRAM é a da plataforma do DOOM', () {
    final pending = _document();
    final board = _board();
    setMemoryType(pending, board, 'instructions', 'sdram');
    // O que insper-riscv/Insper-RISC-V declara em doom/platform.yaml.
    expect(_at(pending, 'data')['offset'], 0);
    expect(_at(pending, 'data')['size'], '60M');
    expect(_at(pending, 'instructions')['size'], '4092K');
    expect(_at(pending, 'instructions')['offset'], '0x03C01000');
    expect(chipSplits(pending.current, board).single.share, 4 << 20);

    setChipShare(pending, board, 'sdram', 16 << 20);
    expect(_at(pending, 'data')['size'], '48M');
    expect(_at(pending, 'instructions')['size'], '16380K');
    expect(_at(pending, 'instructions')['offset'], '0x03001000');

    // O que não vale não muda nada.
    for (final bad in [0, -4096, 64 << 20, 128 << 20, 5000]) {
      setChipShare(pending, board, 'sdram', bad);
      expect(chipSplits(pending.current, board).single.share, 16 << 20);
    }
    setMemoryType(pending, board, 'instructions', 'emulated');
    expect(pending.dirty, isFalse);
  });

  test('a capacidade da SRAM e da NOR vem dos arquivos de chip', () {
    final chips = tempDir(addTearDown);
    File('${chips.path}/IS61WV102416BLL-10.yaml')
        .writeAsStringSync('organization: {words: 1048576, width: 16}\n');
    final board = _board('de2-115');
    expect(chipBytes(board, 'sram'), isNull);
    final sized = boardWithChipSizes(board, chips.path);
    expect(chipBytes(sized, 'sram'), 2 << 20);
    // Sem o arquivo do chip, a capacidade fica desconhecida.
    expect(chipBytes(sized, 'flash'), isNull);
    expect(chipBytes(sized, 'sdram'), 128 << 20);
  });

  testWidgets('um lado da SDRAM recebe o resto do outro, sem recortar', (
    tester,
  ) async {
    final pending = _document();
    setMemoryType(pending, _board(), 'instructions', 'sdram');
    await _show(tester, pending);
    expect(find.text('Divisão da SDRAM (chip de 64 MB)'), findsOneWidget);
    const data = ValueKey('split-data');
    const instructions = ValueKey('split-instructions');
    String text(Key key) =>
        tester.widget<TextField>(find.byKey(key)).controller!.text;
    expect(text(data), '60M');
    expect(text(instructions), '4M');

    await tester.ensureVisible(find.byKey(data));
    await tester.enterText(find.byKey(data), '56M');
    await tester.pump();
    expect(text(instructions), '8M');
    expect(_at(pending, 'instructions')['size'], '8188K');

    await tester.enterText(find.byKey(data), '100M');
    await tester.pump();
    expect(find.textContaining('Não cabe'), findsOneWidget);
    expect(text(data), '100M');
    expect(_at(pending, 'data')['size'], '56M');
  });

  testWidgets('o tamanho num chip diz a capacidade e acusa o que passa', (
    tester,
  ) async {
    final pending = _document();
    await _show(tester, pending);
    expect(find.text('O chip desta placa tem 64 MB.'), findsOneWidget);
    const size = ValueKey('size-data-0');
    await tester.ensureVisible(find.byKey(size));
    await tester.enterText(find.byKey(size), '128M');
    await tester.pump();
    expect(find.textContaining('Passa do chip'), findsOneWidget);
    expect(_at(pending, 'data')['size'], '128M');
  });

  test('o describe diz se há memória simulada em LUTs', () {
    final description = BaseDescription(fixtureData('describe'));
    expect(description.lutStorage, isTrue);
    expect(description.onchipFirstWithBus, isTrue);
    expect(BaseDescription(const {}).lutStorage, isFalse);
  });

  testWidgets('o seletor tem três grupos, e LUTs só com o Tools que as faz', (
    tester,
  ) async {
    final pending = _document();
    Future<void> show({required bool lut}) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: MemoryForm(
                pending: pending,
                onChanged: () => setState(() {}),
                hasBoard: true,
                board: _board(),
                lutStorage: lut,
              ),
            ),
          ),
        ),
      ),
    );
    const key = ValueKey('type-data-lut');

    await show(lut: false);
    for (final group in [
      'RAM interna do Core',
      'Memória simulada na FPGA',
      'Chips da placa',
    ]) {
      expect(find.text(group), findsNWidgets(2), reason: group);
    }
    expect(find.byKey(key), findsNothing);

    await show(lut: true);
    await _tap(tester, key);
    expect(_at(pending, 'data')['type'], 'emulated');
    expect(_at(pending, 'data')['storage'], 'lut');
    // Os blocos de RAM são o padrão: o campo não é escrito.
    await _tap(tester, const ValueKey('type-data-emulated'));
    expect(_at(pending, 'data').containsKey('storage'), isFalse);
    await _tap(tester, key);
    await _tap(tester, const ValueKey('type-data-sdram'));
    expect(pending.dirty, isFalse);
  });

  testWidgets('os rótulos dizem onde a memória fica', (tester) async {
    await _show(tester, _document());
    expect(find.text('Em blocos de RAM, dentro do Core'), findsWidgets);
    expect(find.text('Em blocos de RAM, no barramento'), findsWidgets);
    expect(find.text('Memória simulada na FPGA'), findsWidgets);
    expect(find.text('Em LUTs, no barramento'), findsNothing);
    await _show(tester, _document(), lutStorage: true);
    expect(find.text('Em LUTs, no barramento'), findsWidgets);
  });

  testWidgets('addr_t menor que o XLEN liga AccessFaults e Zicsr', (
    tester,
  ) async {
    final pending = _document();
    List<Object?> extensions() => [
      for (final e in valueAt(pending.current, ['core', 'extensions']) as List)
        e,
    ];
    pending.set(['core', 'extensions'], <String>[]);
    await _show(tester, pending);
    const field = ValueKey('address-bits');
    await tester.ensureVisible(find.byKey(field));
    await tester.enterText(find.byKey(field), '24');
    await tester.pump();
    expect(valueAt(pending.current, ['address_bits']), 24);
    expect(extensions(), containsAll(['Zicsr', 'AccessFaults']));
    expect(hasNarrowAddress(pending.current), isTrue);

    // Voltar ao XLEN solta o travamento: o documento deixa de ser estreito.
    await tester.enterText(find.byKey(field), '32');
    await tester.pump();
    expect(hasNarrowAddress(pending.current), isFalse);
    // Nada é repetido ao ligar de novo.
    await tester.enterText(find.byKey(field), '24');
    await tester.pump();
    expect(extensions().where((e) => e == 'AccessFaults'), hasLength(1));
  });

  testWidgets('adiciona, troca o tipo e remove, nunca a primeira', (
    tester,
  ) async {
    final pending = _document();
    await _show(tester, pending);
    expect(find.textContaining('Todas ficam antes dos dados'), findsNothing);
    await _tap(tester, _add);
    expect(find.textContaining('Todas ficam antes dos dados'), findsOneWidget);
    expect(find.textContaining('Começa em 0x00020000'), findsOneWidget);
    // A emulada depois da primeira só muda recompilando.
    expect(find.textContaining('Não é gravada com a placa'), findsOneWidget);
    // As seguintes têm endereço livre; vazio, colada na anterior.
    const base = ValueKey('base-instructions-1');
    await tester.ensureVisible(find.byKey(base));
    await tester.enterText(find.byKey(base), '0x00100000');
    await tester.pump();
    expect(_at(pending, 'instructions', 1)['base'], '0x00100000');
    expect(find.textContaining('intervalo de 896K'), findsOneWidget);
    await tester.enterText(find.byKey(base), '');
    await tester.pump();
    expect(_at(pending, 'instructions', 1).containsKey('base'), isFalse);
    expect(find.byKey(const ValueKey('remove-instruction-0')), findsNothing);
    // Dentro do Core só a primeira.
    expect(
      find.byKey(const ValueKey('type-instructions-onchip')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('type-instructions-1-onchip')),
      findsNothing,
    );
    await _tap(tester, const ValueKey('type-instructions-1-sdram'));
    expect(_types(pending), ['emulated', 'sdram']);
    // A SDRAM sem a que grava em execução não ganha o aviso.
    expect(find.textContaining('Não é gravada com a placa'), findsNothing);
    await _tap(tester, const ValueKey('remove-instruction-1'));
    expect(pending.dirty, isFalse);
  });

  // O caso do DOOM com o menu no Core: BOOT, menu nos blocos, o motor na SDRAM
  // e os dados na mesma SDRAM.
  test('menu no Core, motor na SDRAM e a divisão com os dados', () {
    final pending = _document();
    final board = _board();
    setMemoryType(pending, board, 'instructions', 'onchip');
    pending.set(['memory', 'instructions', 0, 'size'], '60K');
    expect(_at(pending, 'instructions').containsKey('cache'), isFalse);
    addMemory(pending, board, 'instructions');
    setMemoryType(pending, board, 'instructions', 'sdram', index: 1);
    expect(_types(pending), ['onchip', 'sdram']);
    expect(_at(pending, 'instructions')['on_bus'], isFalse);
    // A cache nunca vai na que está dentro do Core.
    expect(_at(pending, 'instructions').containsKey('cache'), isFalse);
    final engine = _at(pending, 'instructions', 1);
    expect(engine['on_bus'], isTrue);
    expect(engine['cache'], {'size_bits': 32768});
    // A janela direta cobre 4K de BOOT mais 60K.
    expect(instructionBases(pending.current), [0x1000, 0x10000]);
    expect(engine['offset'], '0x03C10000');
    expect(engine['size'], '4032K');
    expect(_at(pending, 'data')['size'], '60M');
    expect(_at(pending, 'data')['offset'], 0);

    removeMemory(pending, board, 'instructions', 1);
    expect(_at(pending, 'data')['size'], '64M');
    expect(_at(pending, 'instructions').containsKey('cache'), isFalse);
    setMemoryType(pending, board, 'instructions', 'emulated');
    expect(pending.dirty, isFalse);
  });

  test('o Core com outras no barramento precisa do Tools que o faz', () {
    final pending = _document();
    final board = _board();
    setMemoryType(pending, board, 'instructions', 'onchip');
    expect(
      canAddMemory(
        board,
        pending.current,
        'instructions',
        onchipWithBus: false,
      ),
      isFalse,
    );
    expect(
      canAddMemory(board, pending.current, 'instructions', onchipWithBus: true),
      isTrue,
    );
  });

  test('várias de dados, também com blocos de dentro do Core', () {
    final pending = _document();
    final board = _board('de2-115');
    addMemory(pending, board, 'data');
    expect(_at(pending, 'data', 1), {
      'type': 'emulated',
      'size': '16K',
      'on_bus': true,
    });
    expect(
      offeredTypes(board, pending.current, 'data', 0, onchipWithBus: true),
      ['emulated', 'onchip', 'sdram', 'sram'],
    );
    setMemoryType(pending, board, 'data', 'sram', index: 1);
    addMemory(pending, board, 'data');
    // Um chip de cada por lado.
    expect(
      offeredTypes(board, pending.current, 'data', 2, onchipWithBus: true),
      ['emulated', 'onchip'],
    );
    expect(memoryBases(pending.current, 'data').first, 0x40000000);
    removeMemory(pending, board, 'data', 2);
    removeMemory(pending, board, 'data', 1);
    expect(pending.dirty, isFalse);

    // Dentro do Core na frente: fora do barramento, sem cache nela, e o
    // `fetch` continua no primeiro segmento.
    pending.set(['memory', 'data', 0, 'fetch'], true);
    setMemoryType(pending, board, 'data', 'onchip');
    expect(_at(pending, 'data').containsKey('fetch'), isFalse);
    addMemory(pending, board, 'data');
    pending.set(['memory', 'data', 0, 'fetch'], true);
    setMemoryType(pending, board, 'data', 'sdram', index: 1);
    expect(_at(pending, 'data')['on_bus'], isFalse);
    expect(_at(pending, 'data')['fetch'], isTrue);
    expect(_at(pending, 'data').containsKey('cache'), isFalse);
    expect(_at(pending, 'data', 1)['cache'], isNotNull);
    expect(_at(pending, 'data', 1)['on_bus'], isTrue);
  });

  test('SRAM nos dois lados é dividida como a SDRAM', () {
    final chips = tempDir(addTearDown);
    File('${chips.path}/IS61WV102416BLL-10.yaml')
        .writeAsStringSync('organization: {words: 1048576, width: 16}\n');
    final board = boardWithChipSizes(_board('de2-115'), chips.path);
    final pending = _document();
    setMemoryType(pending, board, 'instructions', 'sram');
    setMemoryType(pending, board, 'data', 'sram');
    final split = chipSplits(pending.current, board).single;
    expect(split.type, 'sram');
    expect(_at(pending, 'data')['offset'], 0);
    expect(
      parseBytes(_at(pending, 'data')['size'])! +
          parseBytes(_at(pending, 'instructions')['size'])!,
      (2 << 20) - 0x1000,
    );
  });

  test('as instruções que crescem empurram a RAM, e ela volta', () {
    final pending = _document();
    final board = _board();
    pending.set(['memory', 'data', 0, 'base'], '0x00400000');
    arrange(pending, board);
    expect(
      valueAt(pending.current, ['memory', 'data', 0, 'base']),
      '0x00400000',
    );
    pending.set(['memory', 'instructions', 0, 'size'], '8M');
    arrange(pending, board);
    expect(
      parseBytes(valueAt(pending.current, ['memory', 'data', 0, 'base'])),
      greaterThanOrEqualTo((8 << 20) + 0x1000),
    );
  });

  testWidgets('sem a base com o decodificador não há outra', (tester) async {
    await _show(tester, _document(), hasDecoder: false);
    expect(tester.widget<OutlinedButton>(find.byKey(_add)).onPressed, isNull);
    expect(find.textContaining('decodificador'), findsWidgets);
    await _show(tester, _document(), hasBoard: false);
    expect(find.byKey(_add), findsNothing);
  });

  testWidgets('sem o memory_support o tipo só é mostrado', (tester) async {
    final json = deepCopy(_board().json) as Map<String, dynamic>;
    json.remove('memory_support');
    await _show(tester, _document(), board: BoardInfo(json));
    expect(find.byKey(_add), findsNothing);
    expect(find.textContaining('não informa que memórias'), findsOneWidget);
    expect(find.byKey(const ValueKey('type-data-emulated')), findsNothing);
  });

  testWidgets('o botão de mais uma memória fica no cabeçalho do lado', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _show(tester, _document());
    for (final (key, title) in [
      ('add-instruction-memory', 'Memória de instruções'),
      ('add-data-memory', 'Memória de dados'),
    ]) {
      final heading = tester.getCenter(find.text(title));
      final button = tester.getCenter(find.byKey(ValueKey(key)));
      expect((button.dy - heading.dy).abs(), lessThan(30), reason: key);
      expect(button.dx, greaterThan(heading.dx), reason: key);
    }
    // Com várias memórias o botão continua um só por lado.
    await _tap(tester, const ValueKey('add-instruction-memory'));
    expect(
      find.byKey(const ValueKey('add-instruction-memory')),
      findsOneWidget,
    );
  });
}
