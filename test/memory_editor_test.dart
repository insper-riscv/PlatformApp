
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/memory_model.dart';
import 'package:platform_app/src/pages/memory_editor.dart';
import 'package:platform_app/src/tools.dart';

String get _repo => 'test/fixtures/base';

void main() {
  group('os tipos de memória dependem da placa e do lado', () {
    test('a DE0-CV só tem SDRAM: sem FLASH de chip nem SRAM', () {
      final board = BoardInfo.read(_repo, 'de0-cv');
      if (board == null) fail('falta um dado em test/fixtures');
      expect(allowedTypes(board, instructions: true), ['onchip', 'emulated', 'sdram']);
      expect(allowedTypes(board, instructions: false), ['onchip', 'emulated', 'sdram']);
    });

    test('a DE2-115 tem SDRAM, SRAM e NOR: FLASH só nas instruções', () {
      final board = BoardInfo.read(_repo, 'de2-115');
      if (board == null) fail('falta um dado em test/fixtures');
      expect(allowedTypes(board, instructions: true), ['onchip', 'emulated', 'flash', 'sdram', 'sram']);
      expect(allowedTypes(board, instructions: false), ['onchip', 'emulated', 'sdram', 'sram']);
    });

    test('a FLASH serial e a FLASH interna do FPGA contam como FLASH', () {
      final nano = BoardInfo.read(_repo, 'de0-nano');
      final lite = BoardInfo.read(_repo, 'de10-lite');
      if (nano == null || lite == null) fail('falta um dado em test/fixtures');
      expect(allowedTypes(nano, instructions: true), contains('flash'));
      expect(allowedTypes(lite, instructions: true), contains('flash'));
      expect(allowedTypes(lite, instructions: false), isNot(contains('flash')));
    });

    test('uma placa sem memórias no catálogo só tem blocos do FPGA e a emulada', () {
      final soc = BoardInfo.read(_repo, 'de10-nano');
      if (soc == null) fail('falta um dado em test/fixtures');
      expect(allowedTypes(soc, instructions: true), ['onchip', 'emulated']);
      expect(allowedTypes(soc, instructions: false), ['onchip', 'emulated']);
    });

    test('os rótulos são curtos, e a emulada é FLASH nas instruções e RAM nos dados', () {
      expect(typeLabel('emulated', instructions: true), 'FLASH emulada');
      expect(typeLabel('emulated', instructions: false), 'RAM emulada');
      for (final t in segmentTypes) {
        expect(typeLabel(t, instructions: true).length, lessThan(24), reason: t);
      }
    });
  });

  testWidgets('só uma interna e uma cache por lado: o botão e a chave ficam desabilitados', (t) async {
    final draft = MemoryDraft(
      bootBase: 0,
      bootBytes: 4096,
      instructions: [SegmentDraft(type: 'onchip', onBus: false, base: 0x1000, size: '28K')],
      data: [
        SegmentDraft(type: 'onchip', onBus: false, base: 0x8000, size: '32K'),
        SegmentDraft(type: 'sdram', onBus: true, base: 0x100000, size: '1M', cacheBits: 4096),
        SegmentDraft(type: 'sram', onBus: true, base: 0x200000, size: '1M'),
      ],
    );
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: MemoryLayoutEditor(draft: draft, onChanged: () {}))),
    ));
    final bars = t.widgetList<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>)).toList();
    // Instruções (1 segmento) e dados (3): a interna de dados é a 2ª barra.
    expect(bars.length, 4);
    expect(bars[1].segments.first.enabled, isTrue, reason: 'a que já é interna continua podendo ser');
    expect(bars[2].segments.first.enabled, isFalse, reason: 'já há uma interna nos dados');
    expect(bars[3].segments.first.enabled, isFalse);
    // A cache: uma só chave, no topo do lado de dados (o de instruções não
    // tem segmento externo, então não mostra).
    final switches = t.widgetList<Switch>(find.byType(Switch)).toList();
    expect(switches.length, 1, reason: 'uma chave de cache, só no lado com externa');
    expect(switches[0].value, isTrue);
  });

  testWidgets('com um segmento por lado não se oferece outro', (t) async {
    final draft = MemoryDraft(
      bootBase: 0,
      bootBytes: 4096,
      instructions: [SegmentDraft(type: 'onchip', onBus: false, base: 0x1000, size: '28K')],
      data: [SegmentDraft(type: 'onchip', onBus: false, base: 0x8000, size: '32K')],
    );
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: MemoryLayoutEditor(draft: draft, onChanged: () {}))),
    ));
    expect(find.text('Adicionar memória externa'), findsNothing);
  });

  testWidgets('adicionar memória externa cria um segmento do tipo que a placa tem', (t) async {
    final board = BoardInfo('x', '', '', {}, [], [], memories: {'sdram'});
    final draft = MemoryDraft(
      bootBase: 0,
      bootBytes: 4096,
      instructions: [],
      data: [SegmentDraft(type: 'onchip', onBus: false, base: 0x8000, size: '32K')],
    );
    var changes = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: MemoryLayoutEditor(draft: draft, board: board, onChanged: () => changes++)),
      ),
    ));
    await t.tap(find.text('Adicionar memória externa').first);
    await t.pump();
    // Sem FLASH de chip na placa, o novo segmento de instruções é a SDRAM.
    expect(draft.instructions.last.type, 'sdram');
    expect(draft.instructions.last.onBus, isTrue);
    expect(changes, 1);
  });
}
