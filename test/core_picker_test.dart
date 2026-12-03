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
}
