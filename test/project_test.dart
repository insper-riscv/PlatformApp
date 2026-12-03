import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/project.dart';

import 'support.dart';

String _message(String folder) {
  try {
    Project.open(folder);
  } on FormatException catch (e) {
    return e.message;
  }
  fail('abriu $folder');
}

void main() {
  test('abre o formato atual e o antigo', () {
    final current = makeProject(tempDir(addTearDown));
    expect(current.layout, ProjectLayout.platform);
    expect(current.platformRelative, 'src/cyclone-v/meu-projeto/platform.yaml');
    final old = makeProject(tempDir(addTearDown), legacy: true);
    expect(old.legacy, isTrue);
    expect(old.workspace, endsWith('Insper-RISC-V'));
  });

  test('abre a pasta que contém um único projeto', () {
    final root = tempDir(addTearDown);
    final inner = Directory(p.join(root.path, 'meu-projeto'))..createSync();
    makeProject(inner);
    expect(Project.open(root.path).folder, inner.path);
  });

  test('explica por que não abre', () {
    final root = tempDir(addTearDown);
    expect(_message(root.path), contains('project.yaml'));
    makeProject(root);
    Directory(p.join(root.path, 'hardware', 'Platform')).deleteSync();
    expect(_message(root.path), contains('Insper-RISC-V'));
    File(p.join(root.path, 'project.yaml'))
        .writeAsStringSync('repo: ..\nplatform: x\n');
    expect(_message(root.path), contains('fora da pasta'));
    File(p.join(root.path, 'project.yaml')).writeAsStringSync('name: [');
    expect(_message(root.path), contains('inválido'));
  });
}
