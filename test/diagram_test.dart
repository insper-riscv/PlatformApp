import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/diagram.dart';
import 'package:platform_app/src/tools/models.dart';

import 'support.dart';

Set<String?> _exts(Diagram d) => {for (final b in d.boxes) b.ext};

void main() {
  final implies = BaseDescription(fixtureData('describe')).profiles.implies;

  test(
    'extensões efetivas incluem o que a matriz diz e tiram Zmmul se há M',
    () {
      expect(effectiveExtensions(['M', 'Zmmul'], implies: implies), ['M']);
      expect(effectiveExtensions(['Zihpm'], implies: implies), [
        'Zicsr',
        'Zihpm',
      ]);
      expect(effectiveExtensions(const [], baseE: true), ['E']);
    },
  );

  test('a base não tem caixa de extensão e cada extensão acrescenta a sua', () {
    expect(_exts(buildCpuDiagram(const [])).whereType<String>(), isEmpty);
    final m = buildCpuDiagram(['M']);
    expect(_exts(m), contains('M'));
    expect(m.boxes.any((b) => b.label == 'multdiv'), isTrue);
    final f = buildCpuDiagram(['Zicsr', 'Zifencei']);
    expect(f.boxes.any((b) => b.label == 'csr_file'), isTrue);
    expect(f.boxes.any((b) => b.label == 'multdiv'), isFalse);
  });

  test('o sistema mostra o que a plataforma real declara', () {
    final view = PlatformView(fixtureData('show'));
    final d = buildTopDiagram(view.document, view.peripherals);
    final labels = d.boxes.map((b) => b.label).toList();
    expect(
      labels,
      containsAll([
        'BOOT_MEMORY',
        'Instruções (emulated)',
        'Dados (sdram)',
        'UART',
        'LEDR',
      ]),
    );
    expect(labels.where((l) => l == 'Cache'), hasLength(2));
  });

  testWidgets('desenha sem erro', (tester) async {
    final d = buildCpuDiagram([
      'M',
      'Zicntr',
      'Zifencei',
      'AccessFaults',
      'Zicond',
    ], implies: implies);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DiagramView(diagram: d)),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
