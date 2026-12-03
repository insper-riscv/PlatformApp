import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/yaml_text.dart';

const sample = '''
# comentário do arquivo
profile: rv32im_zicntr   # perfil
regions:
  - {name: BOOT_MEMORY, base: 0x00000000, size: 4K,   kind: rom, exec: true}
  - {name: RAM,         base: 0x40000000, size: 16M, kind: ram}
boot:
  entry: 0x00001000
memory:
  icache: {enabled: true, size_bits: 32768}
clocks:
  core: {mhz: 50, phase_ps: 8250}
extras: [Zimop, Zicond]
strict_periph: true
''';

void main() {
  test('replaceBlock passa por linha em branco e comentário dentro do bloco', () {
    final y = YamlText('peripherals:\n  A:\n    base: 1\n\n# nota\n  B:\n    base: 2\n\n# relógios\nclocks:\n  core: {mhz: 50}\n')
      ..replaceBlock('peripherals', ['  C:', '    base: 3']);
    expect(y.text, 'peripherals:\n  C:\n    base: 3\n\n# relógios\nclocks:\n  core: {mhz: 50}\n');
  });

  test('setTopScalar mantém o comentário da linha', () {
    final y = YamlText(sample)..setTopScalar('profile', 'rv32im');
    expect(y.text, contains('profile: rv32im   # perfil'));
    expect(y.parse()['profile'], 'rv32im');
  });

  test('setFlowField troca um campo de mapa em fluxo', () {
    final y = YamlText(sample)
      ..setFlowField('icache', 'size_bits', '65536')
      ..setFlowField('core', 'mhz', '100');
    final doc = y.parse();
    expect((doc['memory'] as Map)['icache']['size_bits'], 65536);
    expect((doc['clocks'] as Map)['core']['mhz'], 100);
    expect((doc['clocks'] as Map)['core']['phase_ps'], 8250);
  });

  test('setNestedScalar troca boot.entry', () {
    final y = YamlText(sample)..setNestedScalar('entry', '0x00002000');
    expect((y.parse()['boot'] as Map)['entry'], 0x2000);
  });

  test('replaceBlock troca as regiões e preserva o resto', () {
    final y = YamlText(sample)
      ..replaceBlock('regions', [
        '  - {name: RAM, base: 0x40000000, size: 1M, kind: ram}',
      ]);
    final doc = y.parse();
    expect((doc['regions'] as List).length, 1);
    expect(doc['extras'], ['Zimop', 'Zicond']);
    expect(y.text, startsWith('# comentário do arquivo'));
  });

  test('chave ausente é erro', () {
    expect(() => YamlText(sample).setTopScalar('nada', '1'), throwsStateError);
  });

  test('platform.yaml real da DE0-CV sobrevive a uma edição', () {
    const path =
        'test/fixtures/base/src/calibration/de0-cv/platform.yaml';
    if (!File(path).existsSync()) fail('falta um dado em test/fixtures');
    final original = File(path).readAsStringSync();
    final y = YamlText(original)..setFlowField('core', 'mhz', '60');
    final diff = [
      for (var i = 0; i < original.split('\n').length; i++)
        if (original.split('\n')[i] != y.text.split('\n')[i]) i
    ];
    expect(diff.length, 1);
  });
}
