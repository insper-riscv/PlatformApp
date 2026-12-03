import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/pages/editor_page.dart';

import 'support.dart';

void main() {
  late Directory root;
  late FakeRunner runner;
  late String check;

  setUp(() {
    root = tempDir(addTearDown);
    check = 'asic_check';
    runner = FakeRunner((call, _, _) {
      final command = call.command;
      if (command.contains('asic')) {
        return fixtureResult(
          command.contains('check') ? check : 'asic_generate',
        );
      }
      if (command.contains('describe')) return fixtureResult('asic_describe');
      if (command.contains('show')) return fixtureResult('asic_show');
      return fixtureResult(fixtureFor(command));
    });
  });

  Future<void> open(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1300, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: EditorPage(
          project: makeProject(root),
          api: fakeApi(runner, root),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> asicTab(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(Tab, 'ASIC'));
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pumpAndSettle();
  }

  testWidgets('o relatório aprovado mostra macros, valores iniciais e células', (
    tester,
  ) async {
    await open(tester);
    await asicTab(tester);
    await press(tester, 'asic-check');
    final data = fixtureData('asic_check');
    expect(find.textContaining('Aprovada'), findsOneWidget);
    expect(find.text('Total: ${data['cells']}'), findsOneWidget);
    expect(
      find.text(
        'Bits sem reset e sem valor inicial: ${data['init_values']['no_init']}',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('rom_1r'), findsWidgets);
    expect(find.textContaining('A conferência não simula'), findsOneWidget);
  });

  testWidgets('o relatório reprovado mostra os erros', (tester) async {
    check = 'asic_check_failed';
    await open(tester);
    await asicTab(tester);
    await press(tester, 'asic-check');
    expect(find.textContaining('Reprovada'), findsOneWidget);
    expect(find.textContaining('[tristate]'), findsWidgets);
    expect(find.textContaining('[missing_macro]'), findsWidgets);
  });

  testWidgets('sem síntese não há números', (tester) async {
    check = 'asic_check_stale';
    await open(tester);
    await asicTab(tester);
    await press(tester, 'asic-check');
    expect(find.textContaining('[stale_top]'), findsOneWidget);
    expect(find.textContaining('A síntese não rodou'), findsOneWidget);
    expect(find.text('Células'), findsNothing);
  });

  testWidgets('gerar mostra os arquivos e reler apaga o resultado', (
    tester,
  ) async {
    await open(tester);
    await asicTab(tester);
    await press(tester, 'asic-generate');
    expect(find.text('Topo: chip_asic_top'), findsOneWidget);
    expect(find.textContaining('macros.json'), findsOneWidget);
    await press(tester, 'action-reload');
    expect(find.text('Topo: chip_asic_top'), findsNothing);
  });

  testWidgets('um projeto de placa não tem a aba ASIC', (tester) async {
    runner.answer = (call, _, _) => fixtureResult(fixtureFor(call.command));
    await open(tester);
    expect(find.widgetWithText(Tab, 'ASIC'), findsNothing);
  });
}
