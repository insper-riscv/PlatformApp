import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/core_settings.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/tools/models.dart';
import 'package:platform_app/src/widgets/core_picker.dart';
import 'package:platform_app/src/widgets/core_settings_form.dart';

import 'support.dart';

PendingDocument _document([Map<String, dynamic>? core]) => PendingDocument({
  'core':
      core ??
      <String, dynamic>{'xlen': 32, 'base': 'I', 'extensions': <String>[]},
});

void main() {
  final profiles = BaseDescription(fixtureData('describe')).profiles;
  CoreParameter parameter(String name) =>
      profiles.parameters.firstWhere((p) => p.name == name);
  RiscvProfile profile(String name) =>
      profiles.riscvProfiles.firstWhere((p) => p.name == name);

  test('o describe traz os perfis e os parâmetros da fase', () {
    expect(
      profiles.riscvProfiles.map((p) => p.name),
      containsAll(['RVI20U32', 'MC100-32', 'MC200-32']),
    );
    expect(
      profiles.parameters.map((p) => p.name),
      containsAll(['MUL_IMPL', 'PRIV_PMP_ENTRIES', 'DBG_MODULE', 'DBG_TRACE']),
    );
    expect({
      ...profiles.extras,
      for (final e in profiles.extensions) e.name,
    }, containsAll(['C', 'Zilsd', 'Zclsd', 'Smepmp']));
    expect(parameter('DBG_TRACE_SINK').plannedValues, ['SMEM']);
  });

  test('o C liga o Zca, que entra no nome do perfil', () {
    expect(effectiveSelection(profiles, {'C'}), containsAll(['C', 'Zca']));
    expect(matchProfile(profiles, 'rv32i', {'C'}), 'rv32i_zca');
    final picked = toggleExtension(profiles, {'Zca'}, 'C', true);
    expect(picked, {'C'});
  });

  test('o padrão não fica no arquivo e o resto vai no tipo certo', () {
    final pending = _document();
    setParameter(pending, parameter('PRIV_PMP_ENTRIES'), '16');
    setParameter(pending, parameter('MUL_IMPL'), 'ASIC_TREE');
    expect((pending.current['core'] as Map)['parameters'], {
      'PRIV_PMP_ENTRIES': 16,
      'MUL_IMPL': 'ASIC_TREE',
    });
    setParameter(pending, parameter('PRIV_PMP_ENTRIES'), '0');
    setParameter(pending, parameter('MUL_IMPL'), 'FPGA_DSP');
    expect((pending.current['core'] as Map).containsKey('parameters'), isFalse);
    expect(pending.dirty, isFalse);
  });

  test('voltar ao padrão apaga o que o arquivo já escrevia', () {
    final pending = _document({
      'xlen': 32,
      'base': 'I',
      'parameters': {'MUL_STAGES': 3},
    });
    setParameter(pending, parameter('MUL_STAGES'), '2');
    expect((pending.current['core'] as Map).containsKey('parameters'), isFalse);
    expect(pending.changes.map((c) => c.op), ['delete', 'delete']);
  });

  test('o que falta ao perfil vem do describe', () {
    final gap = profileGap(
      profiles,
      profile('MC100-32'),
      base: 'rv32e',
      selected: {'M', 'C', 'Zicntr'},
      parameters: {},
    );
    expect(gap.base, 'rv32i');
    expect(gap.extensions, containsAll(['Zihpm', 'Ztso', 'Interrupts']));
    // O Zca vem do C e o Zicsr do Zicntr.
    expect(gap.extensions, isNot(contains('Zca')));
    expect(gap.extensions, isNot(contains('Zicsr')));
    expect(gap.parameters['PRIV_PMP_ENTRIES'], ['16', '64']);
    expect(gap.description, contains('PRIV_PMP_ENTRIES 16 ou 64'));
  });

  /// Uma descrição com parâmetros ainda sem hardware.
  final planned = ProfilesInfo({
    'parameters': [
      {
        'name': 'DBG_MODULE',
        'type': 'boolean',
        'values': ['false', 'true'],
        'default': 'false',
        'planned': true,
      },
      {
        'name': 'DBG_JTAG',
        'type': 'dbg_jtag_t',
        'values': ['NONE', 'PINS'],
        'default': 'NONE',
        'planned': true,
      },
    ],
  });

  Future<void> show(
    WidgetTester tester,
    PendingDocument pending, [
    ProfilesInfo? described,
  ]) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => CoreSettingsForm(
                profiles: described ?? profiles,
                pending: pending,
                onChanged: () => setState(() {}),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('escolher o perfil e ligar o que falta', (tester) async {
    final pending = _document();
    await show(tester, pending);

    await tester.tap(find.byKey(const ValueKey('riscv-profile:null')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MC200-32').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Falta para o MC200-32'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('complete-profile')));
    await tester.pumpAndSettle();

    final core = pending.current['core'] as Map;
    expect(core['riscv_profile'], 'MC200-32');
    expect((core['parameters'] as Map)['PRIV_PMP_ENTRIES'], 16);
    expect(
      profileGap(
        profiles,
        profile('MC200-32'),
        base: 'rv32i',
        selected: coreFromDefaults(core)!.selected,
        parameters: writtenParameters(core),
      ).isEmpty,
      isTrue,
    );
    expect(find.textContaining('Falta para o'), findsNothing);
  });

  testWidgets('o que não tem hardware não se liga', (tester) async {
    await show(tester, _document(), planned);
    final tile = tester.widget<SwitchListTile>(
      find.byKey(const ValueKey('parameter-DBG_MODULE')),
    );
    expect(tile.onChanged, isNull);
    final jtag = tester.widget<DropdownButton<String>>(
      find.descendant(
        of: find.byKey(const ValueKey('parameter-DBG_JTAG:NONE')),
        matching: find.byType(DropdownButton<String>),
      ),
    );
    expect(jtag.onChanged, isNull);
  });

  testWidgets('um valor planejado fica na lista, sem poder ser escolhido', (
    tester,
  ) async {
    await show(tester, _document());
    final sink = tester.widget<DropdownButton<String>>(
      find.descendant(
        of: find.byKey(const ValueKey('parameter-DBG_TRACE_SINK:RAM')),
        matching: find.byType(DropdownButton<String>),
      ),
    );
    final enabled = {for (final item in sink.items!) item.value: item.enabled};
    expect(enabled['SMEM'], isFalse);
    expect(enabled['PIB'], isTrue);
  });
}
