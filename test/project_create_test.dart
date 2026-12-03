import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/project_create.dart';
import 'package:platform_app/src/tools/envelope.dart';
import 'package:platform_app/src/tools/runner.dart';

import 'support.dart';

/// A resposta real do `new-project`, com a pasta do `--dir` da chamada.
RunResult _made(
  Call call, {
  String name = 'new_project',
  bool generationFailed = false,
}) {
  final dir = call.command[call.command.indexOf('--dir') + 1];
  final project = Directory(p.join(dir, 'meu-projeto'))..createSync();
  File(p.join(project.path, 'project.yaml')).writeAsStringSync('novo\n');
  final doc = fixtureJson(name);
  (doc['data'] as Map)['project'] = project.path;
  if (generationFailed) {
    doc['ok'] = false;
    doc['error'] = {'code': 'generation_failed', 'message': 'falhou ao gerar'};
  }
  return RunResult(generationFailed ? 1 : 0, jsonEncode(doc), '');
}

Matcher _code(String code) =>
    throwsA(isA<ToolsError>().having((e) => e.code, 'code', code));

List<String> _names(Directory d) =>
    [for (final e in d.listSync()) p.basename(e.path)]..sort();

void main() {
  late Directory root;
  late Directory projects;

  setUp(() {
    root = tempDir(addTearDown);
    projects = Directory(p.join(root.path, 'projetos'))..createSync();
    Directory(p.join(projects.path, 'outro')).createSync();
  });

  Future<CreatedProject> create(RunResult Function(Call) answer) =>
      createProject(fakeApi(FakeRunner((call, _, _) => answer(call)), root), {
        'name': 'Meu Projeto',
        'target': 'fpga',
        'board': 'de0-cv',
      }, projects.path);

  test(
    'o projeto pronto vai para a pasta de projetos e a provisória some',
    () async {
      final made = await create(_made);
      expect(made.folder, p.join(projects.path, 'meu-projeto'));
      expect(made.generationError, isNull);
      expect(_names(projects), ['meu-projeto', 'outro']);
    },
  );

  test('com a geração falhando o projeto fica, como o contrato diz', () async {
    final made = await create((c) => _made(c, generationFailed: true));
    expect(made.generationError!.code, 'generation_failed');
    expect(File(p.join(made.folder, 'project.yaml')).existsSync(), isTrue);
    expect(_names(projects), ['meu-projeto', 'outro']);
  });

  test('uma pasta que já existe não é tocada', () async {
    final old = Directory(p.join(projects.path, 'meu-projeto'))..createSync();
    File(p.join(old.path, 'meu.txt')).writeAsStringSync('meu');
    await expectLater(create(_made), _code('exists'));
    expect(File(p.join(old.path, 'meu.txt')).readAsStringSync(), 'meu');
    expect(_names(old), ['meu.txt']);
    expect(_names(projects), ['meu-projeto', 'outro']);
  });

  test('cancelar apaga só o que esta execução escreveu', () async {
    await expectLater(
      create((c) {
        _made(c);
        return RunResult(137, '', '', outcome: RunOutcome.cancelled);
      }),
      _code('cancelled'),
    );
    expect(_names(projects), ['outro']);
  });

  test('um erro do Tools não deixa nada', () async {
    await expectLater(
      create((_) => fixtureResult('err_unknown_board')),
      _code('unknown_board'),
    );
    expect(_names(projects), ['outro']);
  });

  test('uma pasta devolvida fora da provisória é recusada', () async {
    await expectLater(
      create((_) => fixtureResult('new_project')),
      _code('invalid_reply'),
    );
    expect(_names(projects), ['outro']);
  });
}
