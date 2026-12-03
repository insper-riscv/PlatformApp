import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/memory_model.dart';
import 'package:platform_app/src/peripherals.dart';
import 'package:platform_app/src/tools.dart';
import 'package:platform_app/src/yaml_text.dart';

const _file = '''
peripherals:
  MEU_BLOCO:
    base: 0x80000000
    size: 64
  VIDEO:
    kind: video
    base: 0x80100000
    instance: 0
    need: optional
    scale: 2
  DISPLAY:
    base: 0x80200000
    size: 1K
  UART:
    base: 0x80300000
    size: 1K
    tx: GPIO_0[0]
    rx: GPIO_0[1]
console: pinos
''';

final _board = BoardInfo('x', '', '', {}, [], []);

Map<String, dynamic> _written(void Function(List<PeripheralInstance>) change) {
  final yaml = YamlText(_file);
  final doc = yaml.parse();
  final instances = instancesOf(doc);
  change(instances);
  applyPeripherals(yaml, doc, instances, _board);
  return peripheralsOf(yaml.parse()).map((k, v) => MapEntry(k, Map<String, dynamic>.from(v)));
}

void main() {
  test('sem mudança, o arquivo volta com as mesmas entradas e a mesma ordem', () {
    final out = _written((_) {});
    expect(out, peripheralsOf(YamlText(_file).parse()));
    expect(out.keys, ['MEU_BLOCO', 'VIDEO', 'DISPLAY', 'UART']);
  });

  test('entrada mudada mantém as chaves que o app não conhece', () {
    final out = _written((list) => list.firstWhere((i) => i.name == 'VIDEO').address = 0x80400000);
    expect(out['VIDEO'], containsPair('base', 0x80400000));
    expect(out['VIDEO'], containsPair('instance', 0));
    expect(out['VIDEO'], containsPair('need', 'optional'));
    expect(out['VIDEO'], containsPair('scale', 2));
    expect(out['UART'], containsPair('tx', 'GPIO_0[0]'));
  });

  test('remover uma instância conhecida não remove a desconhecida', () {
    final out = _written((list) => list.removeWhere((i) => i.name == 'VIDEO'));
    expect(out.keys, ['MEU_BLOCO', 'DISPLAY', 'UART']);
  });
}
