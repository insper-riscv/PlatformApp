import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/profile_matrix.dart';

ProfileMatrix _matrix() {
  const exts = ['Zicclsm', 'Zicsr', 'Zicntr', 'Zihpm', 'Zifencei', 'Zimop', 'Zicond', 'Zmmul', 'M'];
  final valid = <String>{'rv32i', 'rv32im', 'rv32im_zicclsm_zicntr_zihpm_zifencei_zimop_zicond', 'rv32e', 'rv32im_zicsr'};
  return ProfileMatrix(['rv32i', 'rv32e', 'rv64i', 'rv64e'], exts, valid,
      implies: {'Zicntr': {'Zicsr'}, 'Zihpm': {'Zicsr'}, 'M': {'Zmmul'}});
}

void main() {
  test('o bloco core vira perfil e extras', () {
    final r = coreToPicker({
      'type': 32,
      'base': 'I',
      'extensions': ['M', 'Zicclsm', 'Zicntr', 'Zihpm', 'Zifencei', 'Zimop', 'Zicond', 'Zihintntl', 'Interrupts', 'AccessFaults'],
    }, _matrix())!;
    expect(r.profile, 'rv32im_zicclsm_zicntr_zihpm_zifencei_zimop_zicond');
    expect(r.extras, {'Zihintntl', 'Interrupts', 'AccessFaults'});
  });

  test('o Tools aceita Zicsr junto de Zicntr: o perfil não o cita', () {
    final r = coreToPicker({'type': 32, 'base': 'i', 'extensions': ['zicsr', 'ZICNTR']}, _matrix())!;
    expect(r.profile, 'rv32i_zicntr');
  });

  test('perfil e extras viram o bloco core', () {
    final core = coreFromPicker('rv32im_zicsr', {'Interrupts'}, _matrix())!;
    expect(core, {
      'type': 32,
      'base': 'I',
      'extensions': ['Zicsr', 'M', 'Interrupts'],
    });
    expect(coreFromPicker('rv32e', {}, _matrix())!['base'], 'E');
    expect(coreFromPicker('rv99i', {}, _matrix()), isNull);
  });

  test('RV64 vira type 64', () {
    final core = coreFromPicker('rv64im', {}, _matrix())!;
    expect(core['type'], 64);
    expect(core['extensions'], ['M']);
  });

  test('base ou largura inválidas não viram perfil', () {
    expect(coreToPicker({'type': 16, 'base': 'I', 'extensions': <String>[]}, _matrix()), isNull);
    expect(coreToPicker({'type': 32, 'base': 'X', 'extensions': <String>[]}, _matrix()), isNull);
  });
}
