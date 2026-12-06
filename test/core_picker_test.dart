import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/tools/models.dart';
import 'package:platform_app/src/widgets/core_picker.dart';

import 'support.dart';

void main() {
  final profiles = BaseDescription(fixtureData('describe')).profiles;

  test('toda combinação válida da matriz é reencontrada', () {
    for (final name in profiles.valid) {
      final base = profiles.bases.firstWhere(name.startsWith);
      final parts = name.substring(base.length).split('_');
      final tokens = {...parts.first.split(''), ...parts.skip(1)};
      final extensions = {
        for (final e in profiles.extensions)
          if (tokens.contains(e.name.toLowerCase())) e.name,
      };
      expect(matchProfile(profiles, base, extensions), name);
    }
  });

  test('o que a extensão implica não entra no nome', () {
    final on = toggleExtension(profiles, {}, 'Zihpm', true);
    expect(on, {'Zihpm'});
    expect(matchProfile(profiles, 'rv32i', on), 'rv32i_zihpm');
    expect(toggleExtension(profiles, on, 'Zihpm', false), isEmpty);
  });

  test('extensões que se excluem não ficam juntas', () {
    final group = profiles.mutuallyExclusive.first;
    final first = toggleExtension(profiles, {}, group[0], true);
    final second = toggleExtension(profiles, first, group[1], true);
    expect(second, contains(group[1]));
    expect(second, isNot(contains(group[0])));
  });

  testWidgets('mostra o perfil que a escolha forma', (tester) async {
    var selected = <String>{};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => CorePicker(
                profiles: profiles,
                base: 'rv32i',
                selected: selected,
                onChanged: (_, s) => setState(() => selected = s),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('RV32I'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, 'M'));
    await tester.pump();
    expect(matchProfile(profiles, 'rv32i', selected), 'rv32im');
    final zmmul = tester.widget<FilterChip>(
      find.widgetWithText(FilterChip, 'Zmmul'),
    );
    expect(zmmul.selected, isTrue);
    expect(zmmul.onSelected, isNull);
  });

  test('o addr_t menor que o XLEN é visto pelo documento', () {
    bool narrow(Map<String, dynamic> d) => hasNarrowAddress(d);
    expect(narrow({}), isFalse);
    expect(narrow({'address_bits': 32}), isFalse);
    expect(narrow({'address_bits': 24}), isTrue);
    // Em RV64 o XLEN é 64, então 32 já é mais estreito.
    expect(
      narrow({
        'address_bits': 32,
        'core': {'type': 64},
      }),
      isTrue,
    );
  });

  testWidgets(
    'endereço estreito liga e tranca AccessFaults, e solta ao voltar',
    (tester) async {
      var narrow = true;
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StatefulBuilder(
                builder: (context, setState) {
                  update = setState;
                  return CorePicker(
                    profiles: profiles,
                    base: 'rv32i',
                    selected: const {},
                    narrowAddress: narrow,
                    onChanged: (_, _) {},
                  );
                },
              ),
            ),
          ),
        ),
      );
      FilterChip chip(String name) =>
          tester.widget<FilterChip>(find.byKey(ValueKey('core-$name')));
      for (final name in ['AccessFaults', 'Zicsr']) {
        expect(chip(name).selected, isTrue, reason: name);
        expect(chip(name).onSelected, isNull, reason: name);
      }
      // O aviso vai na dica da etiqueta.
      final tip = tester.widget<Tooltip>(
        find.ancestor(
          of: find.byKey(const ValueKey('core-AccessFaults')),
          matching: find.byType(Tooltip),
        ),
      );
      expect(
        tip.message,
        contains(
          'Já incluída por o barramento de endereços (addr_t) menor que o XLEN',
        ),
      );

      update(() => narrow = false);
      await tester.pump();
      for (final name in ['AccessFaults', 'Zicsr']) {
        expect(chip(name).selected, isFalse, reason: name);
        expect(chip(name).onSelected, isNotNull, reason: name);
      }
    },
  );
}
