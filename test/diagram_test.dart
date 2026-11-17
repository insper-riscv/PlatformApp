import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/diagram.dart';
import 'package:platform_app/src/memory_model.dart';
import 'package:platform_app/src/peripherals.dart';

Set<String?> _exts(Diagram d) => {for (final b in d.boxes) b.ext};

void main() {
  test('extensões efetivas incluem as implícitas e tiram Zmmul se há M', () {
    expect(effectiveExtensions(['M', 'Zmmul']), ['M']);
    expect(effectiveExtensions(['Zihpm']), ['Zicsr', 'Zicntr', 'Zihpm']);
    expect(effectiveExtensions(['AccessFaults']), ['Zicsr', 'AccessFaults']);
    expect(effectiveExtensions(const [], baseE: true), ['E']);
  });

  test('a base não tem caixa de extensão e cada extensão acrescenta a sua', () {
    expect(_exts(buildCpuDiagram(const [])).whereType<String>(), isEmpty);
    final m = buildCpuDiagram(['M']);
    expect(_exts(m), contains('M'));
    expect(m.boxes.any((b) => b.label == 'multdiv'), isTrue);
    expect(m.boxes.any((b) => b.label == 'muldiv_stall' && b.ext == 'M'), isTrue);
    final f = buildCpuDiagram(['Zicsr', 'Zifencei']);
    expect(f.boxes.any((b) => b.label == 'csr_file'), isTrue);
    expect(f.boxes.any((b) => b.label == 'fencei_busy'), isTrue);
    expect(f.boxes.any((b) => b.label == 'multdiv'), isFalse);
  });

  test('Zicntr só muda o csr_file: etiqueta, sem caixa nova', () {
    final d = buildCpuDiagram(['Zicntr']);
    final csr = d.boxes.firstWhere((b) => b.label == 'csr_file');
    expect(csr.badges, ['Zicntr']);
    expect(d.boxes.where((b) => b.ext == 'Zicntr'), isEmpty);
  });

  test('o top level mostra a cache só com segmento externo', () {
    final mem = MemoryDraft.fromMemory({
      'boot': {'base': 0, 'size': '4K'},
      'instructions': [
        {'type': 'emulated', 'base': 0x40000000, 'size': '1M', 'on_bus': true, 'cache': {'size_bits': 4096}}
      ],
      'data': [
        {'type': 'onchip', 'base': 0x10000, 'size': '64K'}
      ],
    });
    final p = PeripheralInstance(name: 'UART0', kind: 'uart_jtag', address: 0x80000000, size: '16');
    final d = buildTopDiagram(mem, [p], addressBits: 32, bootBytes: 4096);
    expect(d.boxes.where((b) => b.label == 'Cache').length, 1);
    expect(d.boxes.any((b) => b.label == 'UART0'), isTrue);
  });

  testWidgets('desenha sem erro', (tester) async {
    final d = buildCpuDiagram(['M', 'Zicntr', 'Zifencei', 'AccessFaults', 'Zicond']);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DiagramView(diagram: d))));
    expect(tester.takeException(), isNull);
  });
}
