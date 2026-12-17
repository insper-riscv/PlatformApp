import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/memory_types.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/tools/models.dart';
import 'package:platform_app/src/widgets/memory_form.dart';

import 'support.dart';

/// O `describe` do Tools com a memória em LUTs (Tools 1.63.0), a partir da
/// resposta de hoje: os campos novos são acrescentados à mão.
Map<String, dynamic> _describe({
  bool onchip = true,
  bool boot = true,
  bool boardOnchip = true,
  bool mlab = true,
  bool loader = true,
}) {
  final json = deepCopy(fixtureData('describe')) as Map<String, dynamic>;
  final limits = json['limits'] as Map<String, dynamic>;
  limits['onchip_storage'] = onchip ? ['block', 'lut'] : ['block'];
  limits['boot_storage'] = boot ? ['block', 'lut'] : ['block'];
  for (final b in json['boards'] as List) {
    final support = (b as Map<String, dynamic>)['memory_support'];
    if (support is! Map<String, dynamic>) continue;
    for (final side in ['instructions', 'data']) {
      for (final t in (support[side] as Map)['types'] as List) {
        final type = t as Map<String, dynamic>;
        type['storage'] = switch (type['type']) {
          'onchip' when boardOnchip => ['block', 'lut'],
          'emulated' => ['block', 'lut'],
          _ => ['block'],
        };
      }
    }
    support['boot'] = {
      'storage': boot ? ['block', 'lut'] : ['block'],
    };
    support['logic'] = {
      'mlab': mlab,
      'logic_unit': mlab ? 'alm' : 'le',
      'logic_total': mlab ? 18480 : 22320,
      'writable_bytes_estimate': mlab ? 40960 : 0,
      'first_instructions_loader': loader,
      'rom_from_bitstream': true,
      'data_host_access': false,
    };
  }
  return json;
}

PendingDocument _document() => PendingDocument(
  deepCopy(fixtureData('show')['document']) as Map<String, dynamic>,
);

Map<dynamic, dynamic> _at(PendingDocument pending, String side, [int i = 0]) =>
    valueAt(pending.current, ['memory', side, i])! as Map;

Future<void> _show(
  WidgetTester tester,
  PendingDocument pending,
  BaseDescription description,
) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: StatefulBuilder(
        builder: (context, setState) => SingleChildScrollView(
          child: MemoryForm(
            pending: pending,
            onChanged: () => setState(() {}),
            hasBoard: true,
            board: description.board('de0-cv'),
            lutStorage: description.lutStorage,
            onchipLutStorage: description.onchipLutStorage,
            bootLutStorage: description.bootLutStorage,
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
  test('o describe novo diz onde a RAM interna e a BOOT podem ficar', () {
    final description = BaseDescription(_describe());
    expect(description.onchipLutStorage, isTrue);
    expect(description.bootLutStorage, isTrue);
    final support = description.board('de0-cv')!.memorySupport!;
    expect(support.instructions.type('onchip')!.storage, ['block', 'lut']);
    expect(support.instructions.type('onchip')!.lutAllowed, isTrue);
    expect(support.instructions.type('sdram')!.lutAllowed, isFalse);
    expect(support.bootStorage, ['block', 'lut']);
    expect(support.bootLutAllowed, isTrue);
    final logic = support.logic!;
    expect(logic.mlab, isTrue);
    expect(logic.logicUnit, 'alm');
    expect(logic.logicTotal, 18480);
    expect(logic.writableBytesEstimate, 40960);
    expect(logic.firstInstructionsLoader, isTrue);
    expect(logic.romFromBitstream, isTrue);
    expect(logic.dataHostAccess, isFalse);
  });

  test('uma base sem os campos novos só tem blocos de RAM', () {
    final json = deepCopy(fixtureData('describe')) as Map<String, dynamic>;
    (json['limits'] as Map<String, dynamic>)
      ..remove('onchip_storage')
      ..remove('boot_storage');
    for (final b in json['boards'] as List) {
      final support = (b as Map<String, dynamic>)['memory_support'];
      if (support is! Map<String, dynamic>) continue;
      support
        ..remove('boot')
        ..remove('logic');
      for (final side in ['instructions', 'data']) {
        for (final t in (support[side] as Map)['types'] as List) {
          (t as Map<String, dynamic>).remove('storage');
        }
      }
    }
    final description = BaseDescription(json);
    expect(description.onchipLutStorage, isFalse);
    expect(description.bootLutStorage, isFalse);
    final support = description.board('de0-cv')!.memorySupport!;
    expect(support.instructions.type('onchip')!.storage, ['block']);
    expect(support.instructions.type('onchip')!.lutAllowed, isNull);
    expect(support.bootStorage, ['block']);
    expect(support.bootLutAllowed, isNull);
    expect(support.logic, isNull);
    expect(BaseDescription(const {}).onchipLutStorage, isFalse);
  });

  testWidgets('a RAM interna tem duas opções, e a de LUTs pede o Tools', (
    tester,
  ) async {
    final pending = _document();
    await _show(tester, pending, BaseDescription(_describe(onchip: false)));
    expect(find.text('Em blocos de RAM, dentro do Core'), findsWidgets);
    expect(find.text('Em LUTs, dentro do Core'), findsNothing);
    expect(find.byKey(const ValueKey('type-data-onchip-lut')), findsNothing);

    // O Tools diz que sim, mas a placa não.
    await _show(
      tester,
      pending,
      BaseDescription(_describe(boardOnchip: false)),
    );
    expect(find.byKey(const ValueKey('type-data-onchip-lut')), findsNothing);

    await _show(tester, pending, BaseDescription(_describe()));
    expect(find.text('Em LUTs, dentro do Core'), findsWidgets);
    expect(find.text('Em blocos de RAM, dentro do Core'), findsWidgets);
    expect(find.text('RAM interna do Core'), findsWidgets);
  });

  testWidgets('escolher LUTs dentro do Core grava storage lut e volta limpo', (
    tester,
  ) async {
    final pending = _document();
    await _show(tester, pending, BaseDescription(_describe()));
    const lut = ValueKey('type-data-onchip-lut');
    const block = ValueKey('type-data-onchip');
    await _tap(tester, block);
    expect(_at(pending, 'data')['type'], 'onchip');
    expect(_at(pending, 'data').containsKey('storage'), isFalse);

    await _tap(tester, lut);
    expect(_at(pending, 'data')['type'], 'onchip');
    expect(_at(pending, 'data')['storage'], 'lut');
    expect(_at(pending, 'data')['on_bus'], isFalse);
    expect(tester.widget<ChoiceChip>(find.byKey(lut)).selected, isTrue);
    expect(
      parseBytes(_at(pending, 'data')['size'])!,
      lessThanOrEqualTo(lutBytes),
    );
    // A descrição da opção aparece como ajuda.
    expect(find.textContaining('ligadas direto ao Core'), findsOneWidget);

    await _tap(tester, block);
    expect(_at(pending, 'data').containsKey('storage'), isFalse);
    expect(tester.widget<ChoiceChip>(find.byKey(block)).selected, isTrue);

    // Dentro do Core em LUTs não vai para um chip: o campo some.
    await _tap(tester, lut);
    await _tap(tester, const ValueKey('type-data-sdram'));
    expect(_at(pending, 'data').containsKey('storage'), isFalse);
    expect(pending.dirty, isFalse);
  });

  testWidgets('nas instruções a primeira dentro do Core também vai a LUTs', (
    tester,
  ) async {
    final pending = _document();
    await _show(tester, pending, BaseDescription(_describe()));
    await _tap(tester, const ValueKey('type-instructions-onchip-lut'));
    expect(_at(pending, 'instructions')['type'], 'onchip');
    expect(_at(pending, 'instructions')['storage'], 'lut');
    expect(_at(pending, 'instructions')['on_bus'], isFalse);
  });

  testWidgets('os avisos da memória em lógica são ajuda, nunca recusa', (
    tester,
  ) async {
    final pending = _document();
    await _show(tester, pending, BaseDescription(_describe()));
    await _tap(tester, const ValueKey('type-data-onchip-lut'));
    expect(find.textContaining('cabem poucos KB'), findsWidgets);
    expect(find.textContaining('cerca de 40K'), findsOneWidget);
    expect(find.textContaining('A JTAG não alcança'), findsOneWidget);
    // Com o carregador, a primeira de instruções não ganha o aviso de ROM.
    await _tap(tester, const ValueKey('type-instructions-onchip-lut'));
    expect(find.textContaining('só muda gerando o bitstream'), findsNothing);
    // Nada foi recusado: a escolha ficou no documento.
    expect(_at(pending, 'data')['storage'], 'lut');

    // Sem MLAB e sem o carregador.
    final plain = _document();
    await _show(
      tester,
      plain,
      BaseDescription(_describe(mlab: false, loader: false)),
    );
    await _tap(tester, const ValueKey('type-instructions-onchip-lut'));
    expect(find.textContaining('só muda gerando o bitstream'), findsOneWidget);
    expect(find.textContaining('não tem MLAB'), findsOneWidget);
    expect(_at(plain, 'instructions')['storage'], 'lut');
  });

  testWidgets('a BOOT em LUTs é uma chave discreta, só quando o Tools a faz', (
    tester,
  ) async {
    const key = ValueKey('boot-lut');
    final off = _document();
    await _show(tester, off, BaseDescription(_describe(boot: false)));
    expect(find.byKey(key), findsNothing);

    final pending = _document();
    await _show(tester, pending, BaseDescription(_describe()));
    expect(tester.widget<SwitchListTile>(find.byKey(key)).value, isFalse);
    await _tap(tester, key);
    expect(valueAt(pending.current, ['memory', 'boot', 'storage']), 'lut');
    expect(tester.widget<SwitchListTile>(find.byKey(key)).value, isTrue);
    expect(find.textContaining('só muda gerando o bitstream'), findsOneWidget);
    expect(
      [for (final c in pending.changes) c.toJson()],
      [
        {
          'op': 'set',
          'path': ['memory', 'boot', 'storage'],
          'value': 'lut',
        },
      ],
    );
    await _tap(tester, key);
    expect(valueAt(pending.current, ['memory', 'boot', 'storage']), isNull);
    expect(pending.dirty, isFalse);
  });

  testWidgets('uma BOOT já em LUTs no arquivo continua visível', (
    tester,
  ) async {
    final pending = _document()..set(['memory', 'boot', 'storage'], 'lut');
    // O Tools não a oferece, mas ela está escrita: a chave deixa desligar.
    await _show(tester, pending, BaseDescription(_describe(boot: false)));
    expect(find.byKey(const ValueKey('boot-lut')), findsOneWidget);
  });
}
