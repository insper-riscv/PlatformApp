import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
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

  group('o zoom do diagrama', () {
    final controller = ScrollController();

    /// O diagrama dentro de uma página que rola, como no editor.
    Future<TransformationController> show(WidgetTester tester) async {
      final d = buildCpuDiagram(['M', 'Zicntr'], implies: implies);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              controller: controller,
              children: [
                DiagramView(diagram: d, height: 300),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      );
      return tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!;
    }

    Future<void> wheel(WidgetTester tester, double dy) async {
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      final at = tester.getCenter(find.byType(DiagramView));
      await tester.sendEventToBinding(pointer.hover(at));
      await tester.sendEventToBinding(pointer.scroll(Offset(0, dy)));
      await tester.pump();
    }

    testWidgets('abre ajustado à área, com o desenho inteiro', (tester) async {
      final transform = await show(tester);
      expect(transform.value.entry(0, 0), lessThanOrEqualTo(1.0));
      expect(transform.value.entry(0, 0), greaterThanOrEqualTo(0.1));
    });

    testWidgets('a roda sem Ctrl rola a página e não dá zoom', (tester) async {
      final transform = await show(tester);
      final before = transform.value.clone();
      await wheel(tester, 120);
      expect(controller.offset, greaterThan(0));
      expect(transform.value, before);
    });

    testWidgets('Ctrl e a roda dão zoom e não rolam a página', (tester) async {
      final transform = await show(tester);
      final scale = transform.value.entry(0, 0);
      final offset = controller.offset;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await wheel(tester, -120);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(transform.value.entry(0, 0), greaterThan(scale));
      expect(controller.offset, offset);
    });

    testWidgets('os botões dão zoom e o ajuste volta ao início', (
      tester,
    ) async {
      final transform = await show(tester);
      final start = transform.value.entry(0, 0);
      await tester.tap(find.byKey(const ValueKey('diagram-zoom-in')));
      await tester.pump();
      expect(transform.value.entry(0, 0), greaterThan(start));
      await tester.tap(find.byKey(const ValueKey('diagram-zoom-out')));
      await tester.tap(find.byKey(const ValueKey('diagram-zoom-out')));
      await tester.pump();
      expect(transform.value.entry(0, 0), lessThan(start));
      await tester.tap(find.byKey(const ValueKey('diagram-fit')));
      await tester.pump();
      expect(transform.value.entry(0, 0), closeTo(start, 1e-9));
    });
  });
}
