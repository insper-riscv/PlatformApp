import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/widgets/memory_form.dart';

void main() {
  Future<PendingDocument> open(WidgetTester tester, String ramBase) async {
    final pending = PendingDocument({
      'memory': {
        'boot': {'base': '0x00000000', 'size': '4K'},
        'instructions': [
          {'type': 'onchip', 'base': '0x00001000', 'size': '64K'},
        ],
        'data': [
          {'type': 'onchip', 'base': ramBase, 'size': '64K'},
        ],
      },
    });
    await tester.binding.setSurfaceSize(const Size(900, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => MemoryForm(
                pending: pending,
                onChanged: () => setState(() {}),
                hasBoard: false,
              ),
            ),
          ),
        ),
      ),
    );
    return pending;
  }

  Future<void> choose(WidgetTester tester, String size) async {
    await tester.tap(find.byKey(const ValueKey('boot-size')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text(size).last,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text(size).last);
    await tester.pumpAndSettle();
  }

  Object? base(PendingDocument pending, String side) =>
      valueAt(pending.current, ['memory', side, 0, 'base']);

  testWidgets('a primeira memória vem colada na BOOT e a RAM sai de baixo', (
    tester,
  ) async {
    final pending = await open(tester, '0x00100000');
    final field = find.byKey(const ValueKey('base-instructions-0'));
    expect(
      tester
          .widget<TextField>(
            find.descendant(of: field, matching: find.byType(TextField)),
          )
          .readOnly,
      isTrue,
    );
    await choose(tester, '64K');
    expect(base(pending, 'instructions'), '0x00010000');
    expect(base(pending, 'data'), '0x00100000');
    expect(find.text('0x00010000'), findsOneWidget);
    await choose(tester, '1M');
    expect(base(pending, 'instructions'), '0x00100000');
    expect(base(pending, 'data'), '0x00110000');
    await choose(tester, '512');
    expect(base(pending, 'instructions'), '0x00000200');
  });

  testWidgets('com os bancos A/B a primeira memória começa em 4K no mínimo', (
    tester,
  ) async {
    final pending = PendingDocument({
      'memory': {
        'boot': {'base': '0x00000000', 'size': '4K'},
        'instructions': [
          {'type': 'onchip', 'base': '0x00001000', 'size': '64K'},
        ],
        'data': <Object>[],
      },
      'flash': {'banks': 'auto'},
    });
    await tester.binding.setSurfaceSize(const Size(900, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => MemoryForm(
                pending: pending,
                onChanged: () => setState(() {}),
                hasBoard: true,
              ),
            ),
          ),
        ),
      ),
    );
    await choose(tester, '512');
    expect(base(pending, 'instructions'), '0x00001000');
    expect(find.textContaining('ela começa em 4K'), findsOneWidget);
    // Sem os bancos ela cola na BOOT, e com eles volta a 4K.
    await tester.tap(find.byKey(const ValueKey('flash-banks')));
    await tester.pumpAndSettle();
    expect(base(pending, 'instructions'), '0x00000200');
    await tester.tap(find.byKey(const ValueKey('flash-banks')));
    await tester.pumpAndSettle();
    expect(base(pending, 'instructions'), '0x00001000');
  });

  testWidgets('o barramento de endereços vai até o XLEN da base', (
    tester,
  ) async {
    await open(tester, '0x00100000');
    final bits = find.byKey(const ValueKey('address-bits'));
    expect(find.textContaining('Até 32, o XLEN'), findsOneWidget);
    await tester.enterText(bits, '40');
    await tester.pump();
    expect(find.text('Use um número de 1 a 32.'), findsOneWidget);

    final wide = PendingDocument({
      'core': {'type': 64},
      'memory': <String, dynamic>{},
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MemoryForm(pending: wide, onChanged: () {}, hasBoard: false),
          ),
        ),
      ),
    );
    expect(find.textContaining('Até 64, o XLEN'), findsOneWidget);
    await tester.enterText(bits, '64');
    await tester.pump();
    expect(find.textContaining('Use um número'), findsNothing);
    expect(wide.current['address_bits'], 64);
  });

  testWidgets('vai até 128M', (tester) async {
    final pending = await open(tester, '0x40000000');
    await choose(tester, '128M');
    expect(valueAt(pending.current, ['memory', 'boot', 'size']), '128M');
    expect(base(pending, 'instructions'), '0x08000000');
    expect(base(pending, 'data'), '0x40000000');
  });
}
