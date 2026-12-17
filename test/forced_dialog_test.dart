import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/forced_choices.dart';
import 'package:platform_app/src/required_extensions.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/tools/models.dart';
import 'package:platform_app/src/widgets/core_picker.dart';
import 'package:platform_app/src/widgets/forced_dialog.dart';

import 'support.dart';

Map<String, dynamic> _document({
  List<String> extensions = const [],
  Map<String, dynamic> peripherals = const <String, dynamic>{},
  int? addressBits,
}) => {
  'core': {'xlen': 32, 'base': 'I', 'extensions': extensions},
  'memory': {'instructions': <Object>[], 'data': <Object>[]},
  'peripherals': peripherals,
  'address_bits': ?addressBits,
};

void main() {
  final profiles = BaseDescription(fixtureData('describe')).profiles;

  group('o que a plataforma liga sozinha é devolvido com o motivo', () {
    test('o addr_t estreito liga o AccessFaults e o Zicsr dele', () {
      final pending = PendingDocument(_document(addressBits: 24));
      final forced = syncRequiredExtensions(pending);
      expect(forced.map((f) => f.extension), ['Zicsr', 'AccessFaults']);
      expect(forced.last.reason, contains('addr_t'));
      expect(syncRequiredExtensions(pending), isEmpty);
    });

    test('o CLINT que entra num núcleo com CSRs liga o Interrupts', () {
      final pending = PendingDocument(_document(extensions: ['Zicsr']));
      expect(syncRequiredExtensions(pending), isEmpty);
      pending.set(['peripherals', 'CLINT'], <String, dynamic>{});
      final forced = syncRequiredExtensions(pending);
      expect(forced.map((f) => f.extension), ['Interrupts', 'AccessFaults']);
      expect(forced.first.reason, contains('CLINT'));
      expect(syncRequiredExtensions(pending), isEmpty);
    });

    test('o CLINT que entra num núcleo sem CSRs liga o Zicsr também', () {
      final pending = PendingDocument(_document());
      pending.set(['peripherals', 'CLINT'], <String, dynamic>{});
      final forced = syncRequiredExtensions(pending);
      expect(forced.map((f) => f.extension), [
        'Zicsr',
        'Interrupts',
        'AccessFaults',
      ]);
    });

    test('o PLIC que entra liga o mesmo que o CLINT', () {
      final pending = PendingDocument(_document());
      pending.set(['peripherals', 'PLIC'], <String, dynamic>{});
      final forced = syncRequiredExtensions(pending);
      expect(forced.map((f) => f.extension), [
        'Zicsr',
        'Interrupts',
        'AccessFaults',
      ]);
    });

    test('só leva as interrupções embora quando CLINT e PLIC saíram', () {
      final pending = PendingDocument(
        _document(
          extensions: ['Zicsr', 'Interrupts'],
          peripherals: {
            'CLINT': <String, dynamic>{},
            'PLIC': <String, dynamic>{},
          },
        ),
      );
      expect(syncRequiredExtensions(pending), isEmpty);
      pending.delete(['peripherals', 'CLINT']);
      expect(syncRequiredExtensions(pending), isEmpty);
      pending.delete(['peripherals', 'PLIC']);
      final forced = syncRequiredExtensions(pending);
      expect(forced.single.extension, 'Interrupts');
      expect(forced.single.on, isFalse);
    });

    test('com o CLINT ou o PLIC no mapa o Interrupts fica travado', () {
      final pending = PendingDocument(_document());
      pending.set(['peripherals', 'PLIC'], <String, dynamic>{});
      syncRequiredExtensions(pending);
      final required = requiredExtensions(pending.current);
      expect(required.keys, containsAll(['Interrupts', 'AccessFaults']));
      expect(required['Interrupts'], contains('PLIC'));
    });

    test('um projeto antigo sem o Interrupts não ganha trava', () {
      final document = _document(
        extensions: ['Zicsr'],
        peripherals: {'CLINT': <String, dynamic>{}},
      );
      expect(requiredExtensions(document), isEmpty);
    });

    test('um projeto que já tem o CLINT sem o Interrupts fica como está', () {
      final pending = PendingDocument(
        _document(
          extensions: ['Zicsr'],
          peripherals: {'CLINT': <String, dynamic>{}},
        ),
      );
      pending.set(['address_bits'], 32);
      expect(syncRequiredExtensions(pending), isEmpty);
    });
  });

  group('o que um clique no núcleo muda junto', () {
    test('ligar o M liga o Zmmul, que ele já inclui', () {
      final forced = explainToggle(
        clicked: 'M',
        before: {'Zmmul'},
        after: {'M'},
        on: true,
        impliedByClicked: {'Zmmul'},
        excludedByClicked: <String>{},
      );
      expect(forced.single.extension, 'Zmmul');
      expect(forced.single.on, isTrue);
      expect(forced.single.reason, contains('M a inclui'));
    });

    test('ligar o Interrupts liga o Zicsr', () {
      final forced = explainToggle(
        clicked: 'Interrupts',
        before: <String>{},
        after: {'Zicsr', 'Interrupts'},
        on: true,
        impliedByClicked: <String>{},
        excludedByClicked: <String>{},
      );
      expect(forced.single.extension, 'Zicsr');
      expect(forced.single.on, isTrue);
    });
  });

  testWidgets('o pop-up aparece ao ligar o M e fecha', (tester) async {
    var selected = <String>{'Zmmul'};
    List<Forced>? seen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Builder(
              builder: (context) => StatefulBuilder(
                builder: (context, setState) => CorePicker(
                  profiles: profiles,
                  base: 'rv32i',
                  selected: selected,
                  onChanged: (_, s) => setState(() => selected = s),
                  onForced: (forced) {
                    seen = forced;
                    showForcedDialog(context, forced);
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.widgetWithText(FilterChip, 'M'));
    await tester.pumpAndSettle();
    expect(seen?.single.extension, 'Zmmul');
    expect(find.byKey(const ValueKey('forced-dialog')), findsOneWidget);
    expect(find.textContaining('Zmmul foi ligada'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('forced-ok')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('forced-dialog')), findsNothing);
  });
}
