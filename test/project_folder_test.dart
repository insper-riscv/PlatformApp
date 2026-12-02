import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/project_folder.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('project_folder_'));
  tearDown(() => root.deleteSync(recursive: true));

  test('pasta com arquivos do usuário está ocupada', () {
    File(p.join(root.path, 'notas.txt')).writeAsStringSync('minhas');
    expect(folderTaken(root.path), isTrue);
  });

  test('pasta ausente ou vazia está livre; arquivo com o nome não', () {
    expect(folderTaken(root.path), isFalse);
    expect(folderTaken(p.join(root.path, 'nova')), isFalse);
    final file = File(p.join(root.path, 'arquivo'))..writeAsStringSync('x');
    expect(folderTaken(file.path), isTrue);
  });

  test('falha apaga a pasta que a criação fez', () {
    final folder = p.join(root.path, 'proj');
    Directory(p.join(folder, 'Insper-RISC-V')).createSync(recursive: true);
    removeFailedProject(folder, existed: false);
    expect(Directory(folder).existsSync(), isFalse);
  });

  test('falha mantém a pasta que já existia, e não segue links', () {
    final folder = p.join(root.path, 'proj');
    final outside = File(p.join(root.path, 'fora.txt'))..writeAsStringSync('fica');
    Directory(p.join(folder, 'Insper-RISC-V')).createSync(recursive: true);
    Link(p.join(folder, 'atalho')).createSync(outside.path);
    removeFailedProject(folder, existed: true);
    expect(Directory(folder).listSync(), isEmpty);
    expect(outside.readAsStringSync(), 'fica');
  });
}
