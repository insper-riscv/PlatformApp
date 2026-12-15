import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/widgets/memory_form.dart';

import 'support.dart';

const _switch = ValueKey('flash-banks');

PendingDocument _document() => PendingDocument(
  deepCopy(fixtureData('show')['document']) as Map<String, dynamic>,
);

Future<void> _show(
  WidgetTester tester,
  PendingDocument pending, {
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
          ),
        ),
      ),
    ),
  ),
);

Future<void> _toggle(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(_switch));
  await tester.tap(find.byKey(_switch));
  await tester.pump();
}

bool _on(WidgetTester tester) =>
    tester.widget<SwitchListTile>(find.byKey(_switch)).value;

List<Map<String, dynamic>> _sent(PendingDocument pending) => [
  for (final change in pending.changes) change.toJson(),
];

void main() {
  testWidgets('desligar os bancos é uma mudança só', (tester) async {
    final pending = _document();
    await _show(tester, pending);
    expect(_on(tester), isTrue);
    await _toggle(tester);
    expect(_on(tester), isFalse);
    expect(_sent(pending), [
      {
        'op': 'delete',
        'path': ['instr_banks', 'banks'],
      },
    ]);
    // Voltar ao salvo não deixa alteração, e os bancos salvos continuam.
    await _toggle(tester);
    expect(_on(tester), isTrue);
    expect(pending.dirty, isFalse);
  });

  testWidgets('ligar numa plataforma sem bancos pede ao Tools', (tester) async {
    final document = deepCopy(fixtureData('show')['document']) as Map;
    document.remove('instr_banks');
    final pending = PendingDocument(document.cast<String, dynamic>());
    await _show(tester, pending);
    expect(_on(tester), isFalse);
    await _toggle(tester);
    expect(_on(tester), isTrue);
    expect(_sent(pending), [
      {
        'op': 'set',
        'path': ['instr_banks', 'banks'],
        'value': 'auto',
      },
    ]);
    await _toggle(tester);
    expect(pending.dirty, isFalse);
  });

  testWidgets('sem placa não há chave', (tester) async {
    await _show(tester, _document(), hasBoard: false);
    expect(find.byKey(_switch), findsNothing);
  });
}
