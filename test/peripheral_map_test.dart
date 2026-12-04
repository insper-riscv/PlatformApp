import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/peripheral_map.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/widgets/peripherals_form.dart';

Map<String, dynamic> document() => {
  'peripherals': {
    'UART': {'base': '0xC0000000', 'size': '1K'},
    'CLINT': {'base': '0xE0000000', 'size': '64K'},
    'PLIC': {'base': '0xF0000000', 'size': '4M'},
  },
};

void main() {
  test('cada um fica alinhado à própria janela, a partir da base', () {
    final placed = packPeripherals(
      document()['peripherals'] as Map,
      0x10000000,
      const {},
    );
    expect(placed, {
      'UART': 0x10000000,
      'CLINT': 0x10010000,
      'PLIC': 0x10400000,
    });
  });

  testWidgets('reorganizar muda os endereços e o novo segue os outros', (
    tester,
  ) async {
    final pending = PendingDocument(document());
    await tester.binding.setSurfaceSize(const Size(900, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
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
    expect(find.text('Interrupções e tempo'), findsOneWidget);
    // O CLINT e o PLIC ficam no primeiro grupo, antes do título do segundo.
    final second = tester.getTopLeft(find.text('Periféricos')).dy;
    for (final key in ['CLINT', 'PLIC']) {
      final card = find.byKey(ValueKey('peripheral-$key'));
      expect(tester.getTopLeft(card).dy, lessThan(second), reason: key);
    }
    final uart = find.byKey(const ValueKey('peripheral-UART'));
    expect(tester.getTopLeft(uart).dy, greaterThan(second));
    final field = find.byKey(const ValueKey('peripheral-base'));
    await tester.enterText(field, '0x10000000');
    await tester.tap(find.byKey(const ValueKey('relocate')));
    await tester.pumpAndSettle();
    expect(
      valueAt(pending.current, ['peripherals', 'PLIC', 'base']),
      '0x10400000',
    );
    expect(find.text('0x10400000'), findsOneWidget);
  });
}
