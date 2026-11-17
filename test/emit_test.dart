import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/yaml_text.dart';

void main() {
  test('emitLines escreve o bloco memory como o platform.yaml do PR', () {
    final memory = <String, dynamic>{
      'boot': {'base': 0, 'size': '4K'},
      'instructions': [
        {
          'type': 'emulated',
          'base': 0x1000,
          'size': '252K',
          'on_bus': true,
          'latency': {'first': 24, 'next': 4},
          'sector_bytes': 4096,
          'cache': {'size_bits': 32768},
        }
      ],
    };
    final text = emitLines(memory, 2).join('\n');
    expect(text, '''
  boot:
    base: 0x00000000
    size: 4K
  instructions:
    - type: emulated
      base: 0x00001000
      size: 252K
      on_bus: true
      latency:
        first: 24
        next: 4
      sector_bytes: 4096
      cache:
        size_bits: 32768''');
    // O que se escreve volta igual quando lido de novo.
    final y = YamlText('memory:\n$text\n');
    expect(y.parse()['memory'], {
      'boot': {'base': 0, 'size': '4K'},
      'instructions': [(memory['instructions'] as List)[0]],
    });
  });

  test('listas simples e mapas vazios', () {
    expect(emitLines({'extensions': ['M', 'Zicsr'], 'x': <String>[]}, 2), ['  extensions:', '    - M', '    - Zicsr', '  x: []']);
  });
}
