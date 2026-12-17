import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/tools/models.dart';
import 'package:platform_app/src/widgets/peripherals_form.dart';

import 'support.dart';

void main() {
  final description = BaseDescription(fixtureData('describe_pins'));
  final board = description.board('de0-cv')!;

  Future<void> show(WidgetTester tester, PendingDocument pending) async {
    await tester.binding.setSurfaceSize(const Size(900, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: PeripheralsForm(
                pending: pending,
                onChanged: () => setState(() {}),
                offers: board.peripherals,
                kinds: description.kinds,
                board: board,
                pins: board.pins,
                pinChoice: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final (offer, key) in [
    ('leds', 'LEDS'),
    ('switches', 'SWITCHES'),
    ('keys', 'KEYS'),
    ('display', 'DISPLAY'),
    ('gpio', 'GPIO'),
  ]) {
    testWidgets('$key: outro bloco leva os pinos livres', (tester) async {
      final first = board.peripherals.firstWhere((o) => o.key == key).block;
      final pending = PendingDocument({
        'peripherals': {
          key: {
            ...first,
            'groups': [
              [1],
            ],
          },
        },
      });
      await show(tester, pending);

      await tester.tap(find.byKey(ValueKey('add-offer-$offer')));
      await tester.pumpAndSettle();

      final added = (pending.current['peripherals'] as Map)['${key}_2'] as Map;
      final pins = ((added['groups'] as List).single as List).cast<int>();
      expect(pins, isNot(contains(1)));
      expect(pins, contains(0));
      expect(pins.length, lessThanOrEqualTo(32));
      expect(added['base'], isNot(first['base']));
    });
  }

  testWidgets('sem pino livre a oferta some', (tester) async {
    final first = board.peripherals.firstWhere((o) => o.key == 'LEDS').block;
    await show(
      tester,
      PendingDocument({
        'peripherals': {'LEDS': first},
      }),
    );

    expect(find.byKey(const ValueKey('add-offer-leds')), findsNothing);
  });
}
