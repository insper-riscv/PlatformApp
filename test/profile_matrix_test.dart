import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/profile_matrix.dart';

ProfileMatrix _matrix() => ProfileMatrix(
      ['rv32i', 'rv32e'],
      ['Zicclsm', 'Zicsr', 'Zicntr', 'Zihpm', 'Zifencei', 'Zimop', 'Zicond', 'Zmmul', 'M'],
      {
        'rv32i', 'rv32im', 'rv32e', 'rv32em', 'rv32i_zicsr', 'rv32i_zicntr',
        'rv32im_zicsr', 'rv32im_zicclsm_zicntr_zihpm_zifencei',
      },
    );

void main() {
  impliedTests();
  realMatrixTest();
  rv64Tests();
  final m = _matrix();

  test('compõe o nome na ordem da matriz, com M como letra', () {
    expect(m.name('rv32i', {'M', 'Zicclsm', 'Zihpm', 'Zicntr', 'Zifencei'}),
        'rv32im_zicclsm_zicntr_zihpm_zifencei');
    expect(m.name('rv32e', {'M'}), 'rv32em');
  });

  test('parse devolve base e extensões', () {
    final p = m.parse('rv32im_zicsr')!;
    expect(p.base, 'rv32i');
    expect(p.extensions, {'M', 'Zicsr'});
    expect(m.parse('rv32im_zicsr_irq'), isNull);
  });

  test('toggle recusa o inválido e troca extensões que se excluem', () {
    expect(m.toggle('rv32i', {'Zicsr'}, 'Zicntr'), {'Zicntr'});
    expect(m.toggle('rv32i', <String>{}, 'Zihpm'), isNull);
    expect(m.toggle('rv32i', <String>{}, 'M'), {'M'});
  });
}

void impliedTests() {
  group('implied', () {
    final m = ProfileMatrix(['rv32i'], ['Zicsr', 'Zihpm', 'Zmmul', 'M'], {'rv32i'},
        implies: {'Zihpm': {'Zicsr'}, 'M': {'Zmmul'}});
    test('M inclui Zmmul e Zihpm inclui Zicsr', () {
      expect(m.implied({'M'}), {'Zmmul'});
      expect(m.implied({'Zihpm'}), {'Zicsr'});
      expect(m.implied({'M', 'Zihpm'}), {'Zmmul', 'Zicsr'});
      expect(m.implied(<String>{}), isEmpty);
    });
  });
}

void realMatrixTest() {
  test('o matrix.yaml real: Zihpm e Zicntr incluem Zicsr, M inclui Zmmul', () {
    final f = File('${Platform.environment['HOME']}/.insper-cache/Insper-RISC-V/Core/profiles/matrix.yaml');
    if (!f.existsSync()) return;
    final m = ProfileMatrix.fromYaml(f.readAsStringSync(), {'rv32i'})!;
    expect(m.implied({'Zihpm'}), {'Zicsr'});
    expect(m.implied({'Zicntr'}), {'Zicsr'});
    expect(m.implied({'M'}), {'Zmmul'});
    expect(m.bases.take(2), ['rv32i', 'rv32e']);
  });
}

void rv64Tests() {
  group('RV64', () {
    test('o matrix.yaml real ganha as bases RV64 virtuais, não suportadas', () {
      final f = File('${Platform.environment['HOME']}/.insper-cache/Insper-RISC-V/Core/profiles/matrix.yaml');
      if (!f.existsSync()) return;
      final m = ProfileMatrix.fromYaml(f.readAsStringSync(), {'rv32i', 'rv32im', 'rv32i_zicsr'})!;
      expect(m.bases, ['rv32i', 'rv32e', 'rv64i', 'rv64e']);
      // As regras valem como no RV32, mas o Tools ainda não aceita o nome.
      expect(m.isValid('rv64im'), isTrue);
      expect(m.isValid('rv64i_zicsr'), isTrue);
      expect(m.isValid('rv64i_zihpm'), isFalse);
      expect(m.supported('rv64im'), isFalse);
      expect(m.supported('rv32im'), isTrue);
    });

    test('com bases RV64 reais na matriz, só vale a lista do Tools', () {
      final m = ProfileMatrix(['rv32i', 'rv64i'], ['M'], {'rv32i', 'rv64i'});
      expect(m.hasRealRv64, isTrue);
      expect(m.isValid('rv64im'), isFalse);
      expect(m.supported('rv64i'), isTrue);
    });
  });
}
