import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/widgets/peripherals_form.dart';

void main() {
  Future<PendingDocument> open(WidgetTester tester) async {
    final pending = PendingDocument({
      'peripherals': {
        'UART': {'base': '0xC0000000', 'size': '1K'},
      },
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => PeripheralsForm(
                pending: pending,
                onChanged: () => setState(() {}),
                offers: const [],
                kinds: const [],
              ),
            ),
          ),
        ),
      ),
    );
    return pending;
  }

  List<Object?> sent(PendingDocument pending) => [
    for (final change in pending.changes) change.toJson(),
  ];

  const auto = {
    'op': 'set',
    'path': ['peripherals', 'UART', 'base'],
    'value': 'auto',
  };

  testWidgets('o botão escreve auto no endereço do cartão', (tester) async {
    final pending = await open(tester);
    await tester.tap(find.byKey(const ValueKey('auto-UART')));
    await tester.pump();
    expect(sent(pending), [auto]);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('base-UART')),
    );
    expect(field.controller!.text, 'auto');
  });

  testWidgets('auto no endereço base vale para todos', (tester) async {
    final pending = await open(tester);
    await tester.enterText(
      find.byKey(const ValueKey('peripheral-base')),
      'AUTO',
    );
    await tester.tap(find.byKey(const ValueKey('relocate')));
    await tester.pump();
    expect(sent(pending), [auto]);
  });
}
