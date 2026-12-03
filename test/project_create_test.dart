import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/project_create.dart';
import 'package:platform_app/src/tools/api.dart';
import 'package:platform_app/src/tools/envelope.dart';
import 'package:platform_app/src/tools/runner.dart';

import 'support.dart';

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

  Future<ProjectDraft> start(RunResult Function(Call) answer) =>
      ProjectDraft.start(
        fakeApi(FakeRunner((call, _, _) => answer(call)), root),
        {'name': 'Meu Projeto', 'target': 'fpga', 'board': 'de0-cv'},
        projects.path,
        operation: Operation(cancel: CancelToken()),
      );

  Future<CreatedProject> finish(
    ProjectDraft draft,
    RunResult Function(Call) answer,
  ) => draft.finish(
    fakeApi(FakeRunner((call, _, _) => answer(call)), root),
    projects.path,
    operation: Operation(cancel: CancelToken()),
  );

  test('o rascunho fica numa pasta provisória até terminar', () async {
    final draft = await start(draftAnswer);
    expect(draft.view.document['core'], isNotNull);
    expect(_names(projects), [startsWith('.criando-'), 'outro']);
    final made = await finish(draft, draftAnswer);
    expect(made.folder, p.join(projects.path, 'meu-projeto'));
    expect(made.generationError, isNull);
    expect(_names(projects), ['meu-projeto', 'outro']);
  });

  test('desistir apaga só a pasta provisória', () async {
    (await start(draftAnswer)).discard();
    expect(_names(projects), ['outro']);
  });

  test('as escolhas vão no apply, que gera de novo, antes de mover', () async {
    final draft = await start(draftAnswer);
    draft.pending.set(['core', 'extensions'], ['M']);
    final commands = <List<String>>[];
    await finish(draft, (call) {
      commands.add(call.command);
      return draftAnswer(call);
    });
    expect(commands.single, contains('apply'));
    expect(commands.single, contains('--generate'));
  });

  test('com a geração falhando o projeto fica', () async {
    final draft = await start(draftAnswer);
    draft.pending.set(['core', 'extensions'], ['M']);
    final made = await finish(draft, (call) {
      final reply = fixtureJson('err_check_failed');
      (reply['error'] as Map)['code'] = 'generation_failed';
      return RunResult(1, jsonEncode(reply), '');
    });
    expect(made.generationError!.code, 'generation_failed');
    expect(Directory(made.folder).existsSync(), isTrue);
    expect(_names(projects), ['meu-projeto', 'outro']);
  });

  test('uma pasta que já existe não é tocada', () async {
    final old = Directory(p.join(projects.path, 'meu-projeto'))..createSync();
    File(p.join(old.path, 'meu.txt')).writeAsStringSync('meu');
    final draft = await start(draftAnswer);
    await expectLater(finish(draft, draftAnswer), _code('exists'));
    expect(File(p.join(old.path, 'meu.txt')).readAsStringSync(), 'meu');
    expect(_names(old), ['meu.txt']);
    draft.discard();
    expect(_names(projects), ['meu-projeto', 'outro']);
  });

  test('cancelar apaga só o que esta execução escreveu', () async {
    await expectLater(
      start((c) {
        draftAnswer(c);
        return RunResult(137, '', '', outcome: RunOutcome.cancelled);
      }),
      _code('cancelled'),
    );
    expect(_names(projects), ['outro']);
  });

  test('um erro do Tools não deixa nada', () async {
    await expectLater(
      start((_) => fixtureResult('err_unknown_board')),
      _code('unknown_board'),
    );
    expect(_names(projects), ['outro']);
  });

  test('uma pasta devolvida fora da provisória é recusada', () async {
    await expectLater(
      start((_) => fixtureResult('new_project')),
      _code('invalid_reply'),
    );
    expect(_names(projects), ['outro']);
  });
}
