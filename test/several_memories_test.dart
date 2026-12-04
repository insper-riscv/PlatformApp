import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/memory_types.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/tools/models.dart';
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
  PendingDocument pending,
  SeveralMemories several, {
  bool hasBoard = true,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: StatefulBuilder(
        builder: (context, setState) => SingleChildScrollView(
          child: MemoryForm(
            pending: pending,
            onChanged: () => setState(() {}),
            hasBoard: hasBoard,
            board: hasBoard ? _board() : null,
            several: several,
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
  test('a versão do Tools e o decodificador decidem o suporte', () {
    for (final version in ['', '1.49.0', '1.56.9', 'dev']) {
      expect(
        severalMemories(version, decoder: true),
        SeveralMemories.oldTools,
        reason: version,
      );
    }
    for (final version in ['1.57.0', '1.57.1', '1.100.0', '2.0.0']) {
      expect(
        severalMemories(version, decoder: true),
        SeveralMemories.supported,
        reason: version,
      );
    }
    expect(severalMemories('1.57.0', decoder: false), SeveralMemories.oldBase);
  });

  test('a memória nova vai sem base e tirá-la não deixa alteração', () {
    final pending = _document();
    addInstructionMemory(pending, _board());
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
    removeInstructionMemory(pending, _board(), 1);
    expect(_types(pending), ['emulated']);
    expect(pending.dirty, isFalse);
  });

  test('SDRAM com instruções e dados divide o chip, e volta ao tirar', () {
    final pending = _document();
    addInstructionMemory(pending, _board());
    addInstructionMemory(pending, _board());
    setInstructionType(pending, _board(), 2, 'sdram');
    expect(_types(pending), ['emulated', 'emulated', 'sdram']);
    // 4M do topo do chip para as instruções, menos o que vem antes no mapa.
    expect(_at(pending, 'instructions', 2)['offset'], '0x03C24000');
    expect(_at(pending, 'instructions', 2)['size'], '3952K');
    expect(_at(pending, 'instructions').containsKey('offset'), isFalse);
    expect(_at(pending, 'data')['offset'], 0);
    expect(_at(pending, 'data')['size'], '60M');
    expect(valueAt(pending.current, ['clocks', 'mem']), isNotNull);

    // Tirar a do meio sobe a da SDRAM, e o começo dela no chip acompanha.
    removeInstructionMemory(pending, _board(), 1);
    expect(_at(pending, 'instructions', 1)['offset'], '0x03C20000');
    expect(_at(pending, 'instructions', 1)['size'], '3968K');

    removeInstructionMemory(pending, _board(), 1);
    expect(_at(pending, 'data')['size'], '64M');
    expect(pending.dirty, isFalse);
  });

  test('trocar o tipo dos dados refaz a divisão da SDRAM', () {
    final pending = _document();
    addInstructionMemory(pending, _board());
    setInstructionType(pending, _board(), 1, 'sdram');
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
    expect(sdramSplit(pending.current, board)!.share, 4 << 20);

    setSdramShare(pending, board, 16 << 20);
    expect(_at(pending, 'data')['size'], '48M');
    expect(_at(pending, 'instructions')['size'], '16380K');
    expect(_at(pending, 'instructions')['offset'], '0x03001000');

    // O que não vale não muda nada.
    for (final bad in [0, -4096, 64 << 20, 128 << 20, 5000]) {
      setSdramShare(pending, board, bad);
      expect(sdramSplit(pending.current, board)!.share, 16 << 20);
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
    await _show(tester, pending, SeveralMemories.oldTools);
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
    await _show(tester, pending, SeveralMemories.oldTools);
    expect(find.text('O chip desta placa tem 64 MB.'), findsOneWidget);
    const size = ValueKey('size-data-0');
    await tester.ensureVisible(find.byKey(size));
    await tester.enterText(find.byKey(size), '128M');
    await tester.pump();
    expect(find.textContaining('Passa do chip'), findsOneWidget);
    expect(_at(pending, 'data')['size'], '128M');
  });

  test('SDRAM entre várias liga a cache de instruções', () {
    final pending = _document();
    pending.delete(['memory', 'instructions', 0, 'cache']);
    addInstructionMemory(pending, _board());
    setInstructionType(pending, _board(), 1, 'sdram');
    expect(_at(pending, 'instructions')['cache'], isNotNull);
  });

  test('cada chip numa memória só, e nenhuma dentro do Core', () {
    final pending = _document();
    final board = _board('de2-115');
    addInstructionMemory(pending, board);
    expect(instructionTypes(board, pending.current, 1), [
      'emulated',
      'flash',
      'sdram',
    ]);
    setInstructionType(pending, board, 1, 'flash');
    expect(instructionTypes(board, pending.current, 0), ['emulated', 'sdram']);
    expect(instructionTypes(board, pending.current, 1), [
      'emulated',
      'flash',
      'sdram',
    ]);
  });

  test('com a primeira ou os dados dentro do Core não há outra', () {
    for (final side in memorySides) {
      final pending = _document();
      setMemoryType(pending, _board(), side, 'onchip');
      expect(canAddInstructionMemory(pending.current), isFalse, reason: side);
    }
    expect(canAddInstructionMemory(_document().current), isTrue);
  });

  testWidgets('o botão só aparece com o Tools e a base que aceitam', (
    tester,
  ) async {
    for (final several in [SeveralMemories.oldTools, SeveralMemories.oldBase]) {
      await _show(tester, _document(), several);
      expect(find.byKey(_add), findsNothing, reason: '$several');
    }
    expect(find.textContaining('decodificador'), findsOneWidget);
    await _show(
      tester,
      _document(),
      SeveralMemories.supported,
      hasBoard: false,
    );
    expect(find.byKey(_add), findsNothing);
  });

  test('o describe diz se há memória simulada em LUTs', () {
    expect(BaseDescription(fixtureData('describe')).lutStorage, isFalse);
    expect(
      BaseDescription({
        'limits': {
          'emulated_storage': ['bram', 'lut'],
        },
      }).lutStorage,
      isTrue,
    );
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
      'Memória simulada',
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

  testWidgets('adiciona, troca o tipo e remove, nunca a primeira', (
    tester,
  ) async {
    final pending = _document();
    await _show(tester, pending, SeveralMemories.supported);
    expect(find.textContaining('só escreve a primeira'), findsNothing);
    await _tap(tester, _add);
    expect(find.textContaining('só escreve a primeira'), findsOneWidget);
    expect(find.textContaining('Começa em 0x00020000'), findsOneWidget);
    // As seguintes têm endereço livre; vazio, colada na anterior.
    const base = ValueKey('base-instructions-1');
    await tester.ensureVisible(find.byKey(base));
    await tester.enterText(find.byKey(base), '0x00100000');
    await tester.pump();
    expect(_at(pending, 'instructions', 1)['base'], '0x00100000');
    await tester.enterText(find.byKey(base), '');
    await tester.pump();
    expect(_at(pending, 'instructions', 1).containsKey('base'), isFalse);
    expect(find.byKey(const ValueKey('remove-instruction-0')), findsNothing);
    // A primeira e os dados deixam de oferecer o acesso direto do Core.
    expect(
      find.byKey(const ValueKey('type-instructions-onchip')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('type-data-onchip')), findsNothing);
    await _tap(tester, const ValueKey('type-instructions-1-sdram'));
    expect(_types(pending), ['emulated', 'sdram']);
    await _tap(tester, const ValueKey('remove-instruction-1'));
    expect(pending.dirty, isFalse);
    expect(
      find.byKey(const ValueKey('type-instructions-onchip')),
      findsOneWidget,
    );
  });
}
