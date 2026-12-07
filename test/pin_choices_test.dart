import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/tools/models.dart';
import 'package:platform_app/src/widgets/peripherals_form.dart';
import 'package:platform_app/src/widgets/pin_choices.dart';

import 'support.dart';

void main() {
  final description = BaseDescription(fixtureData('describe_pins'));
  final board = description.board('de0-cv')!;

  Future<void> show(
    WidgetTester tester,
    PendingDocument pending, {
    bool pinChoice = true,
  }) async {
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
                pinChoice: pinChoice,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  PendingDocument document({Map<String, dynamic>? extra}) => PendingDocument({
    'peripherals': {
      'SERIAL': {'kind': 'uart', 'base': '0x80220000'},
      ...?extra,
    },
  });

  List<String> items(WidgetTester tester, String signal) {
    final field = tester.widget<DropdownButton<String>>(
      find.descendant(
        of: find.byKey(ValueKey('pin-SERIAL-$signal-0-')),
        matching: find.byType(DropdownButton<String>),
      ),
    );
    return [for (final i in field.items!) i.value!];
  }

  testWidgets('a lista traz só os pinos livres na direção do sinal', (
    tester,
  ) async {
    await show(
      tester,
      document(
        extra: {
          'BUS': {
            'kind': 'i2c',
            'base': '0x80230000',
            'pins': {'scl': 'GPIO_0[0]', 'sda': 'GPIO_0[1]'},
          },
          'EXP': {
            'kind': 'gpio',
            'role': 'gpio',
            'base': '0x80240000',
            'groups': [
              [2, 3],
            ],
          },
        },
      ),
    );
    // Sem o papel `serial` na placa, a seção vem aberta.
    expect(description.peripheralPins, isTrue);
    final tx = items(tester, 'tx');
    expect(tx, contains('GPIO_0[4]'));
    for (final busy in ['GPIO_0[0]', 'GPIO_0[1]', 'GPIO_0[2]', 'GPIO_0[3]']) {
      expect(tx, isNot(contains(busy)));
    }
    // Os pinos de componentes fixos não aparecem.
    expect(tx.where((n) => n.startsWith('LEDR')), isEmpty);
    expect(tx.where((n) => n.startsWith('SW')), isEmpty);
    expect(find.textContaining('não ligue sinais de 5 V'), findsWidgets);
    // O controle de fluxo desligado não pede pinos.
    expect(find.byKey(const ValueKey('pin-SERIAL-cts-0-')), findsNothing);
  });

  testWidgets('escolher e voltar ao padrão mudam o `pins`', (tester) async {
    final pending = document();
    await show(tester, pending);
    await tester.tap(find.byKey(const ValueKey('pin-SERIAL-tx-0-')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GPIO_0[0] · PIN_N16 · IO').last);
    await tester.pumpAndSettle();
    expect(valueAt(pending.current, ['peripherals', 'SERIAL', 'pins']), {
      'tx': 'GPIO_0[0]',
    });
    await tester.tap(find.byKey(const ValueKey('pin-SERIAL-tx-0-GPIO_0[0]')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Escolha um pino').last);
    await tester.pumpAndSettle();
    expect(pending.dirty, isFalse);
  });

  testWidgets('um sinal de vários bits se completa e vai em lista', (
    tester,
  ) async {
    final pending = PendingDocument({
      'peripherals': {
        'CARD': {
          'kind': 'sd_spi',
          'base': '0x80220000',
          'pins': <String, Object?>{},
        },
      },
    });
    await show(tester, pending);
    await tester.tap(find.text('Pinos da placa por sinal'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pin-CARD-dat-0-')));
    await tester.pumpAndSettle();
    // O pino próprio do cartão vem antes dos conectores.
    await tester.tap(find.text('SD_DATA[0] · PIN_K9 · IO').last);
    await tester.pumpAndSettle();
    final dat = valueAt(pending.current, [
      'peripherals',
      'CARD',
      'pins',
      'dat',
    ]);
    expect(dat, [for (var i = 0; i < 4; i++) 'SD_DATA[$i]']);
  });

  testWidgets('sem o suporte do Tools não há listas', (tester) async {
    await show(tester, document(), pinChoice: false);
    expect(find.byType(PinChoices), findsNothing);
  });

  testWidgets('o diálogo sugere o nome e leva os pinos', (tester) async {
    final pending = document();
    await show(tester, pending);
    await tester.tap(find.byKey(const ValueKey('add-by-type')));
    await tester.pumpAndSettle();
    expect(find.text('O que a placa oferece'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('peripheral-kind')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I²C').last);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('peripheral-name')))
          .controller!
          .text,
      'I2C',
    );
    await tester.tap(find.byKey(const ValueKey('pin-new-i2c-scl-0-')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GPIO_0[0] · PIN_N16 · IO').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-by-kind')));
    await tester.pumpAndSettle();
    expect(valueAt(pending.current, ['peripherals', 'I2C']), {
      'kind': 'i2c',
      'base': 'auto',
      'pins': {'scl': 'GPIO_0[0]'},
    });
  });
}
