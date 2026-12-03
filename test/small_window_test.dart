import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/pages/editor_page.dart';
import 'package:platform_app/src/theme.dart';

import 'support.dart';

void main() {
  // O menor tamanho que a janela aceita; um estouro de layout falha o teste.
  testWidgets('o editor cabe no tamanho mínimo da janela', (tester) async {
    final Directory root = tempDir(addTearDown);
    await tester.binding.setSurfaceSize(const Size(800, 560));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final runner = FakeRunner(
      (call, _, _) => fixtureResult(fixtureFor(call.command)),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: insperTheme(Brightness.light),
        home: EditorPage(
          project: makeProject(root),
          api: fakeApi(runner, root),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final tab in ['Núcleo', 'Memória', 'Periféricos']) {
      await tester.tap(find.widgetWithText(Tab, tab));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });
}
