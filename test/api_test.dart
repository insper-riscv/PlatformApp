import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/tools/api.dart';
import 'package:platform_app/src/tools/changes.dart';

import 'support.dart';

void main() {
  late Directory root;
  late FakeRunner runner;
  late ToolsApi api;

  setUp(() {
    root = tempDir(addTearDown);
    runner = FakeRunner(
      (call, _, _) => fixtureResult(fixtureFor(call.command)),
    );
    api = fakeApi(runner, root);
  });

  test('a pasta padrão da base é a do Tools', () {
    expect(
      ToolsApi.defaultBaseFolder({'HOME': '/h'}),
      '/h/.cache/riscv-tools/base',
    );
    expect(
      ToolsApi.defaultBaseFolder({'HOME': '/h', 'XDG_CACHE_HOME': '/c'}),
      '/c/riscv-tools/base',
    );
  });

  test(
    'os comandos da base passam sempre --base e montam a pasta que a contém',
    () async {
      await api.baseStatus(remote: false);
      await api.baseFetch();
      await api.baseUpdate();
      await api.describe(board: 'de0-cv');
      for (final call in runner.calls) {
        expect(call.command, containsAllInOrder(['--base', api.baseFolder]));
        expect(call.mounts, contains(p.dirname(api.baseFolder)));
      }
      expect(runner.calls[0].command, contains('--no-remote'));
      expect(runner.calls[1].command, isNot(contains('--source')));
      expect(
        runner.calls[3].command,
        containsAllInOrder(['--board', 'de0-cv']),
      );
    },
  );

  test('uma origem em pasta local é montada no contêiner', () async {
    final source = Directory(p.join(root.path, 'Platform'))..createSync();
    api.source = source.path;
    await api.baseFetch();
    expect(
      runner.calls.single.command,
      containsAllInOrder(['--source', source.path]),
    );
    expect(runner.calls.single.mounts, contains(source.path));
  });

  test(
    'o describe de um projeto atual usa --root; o de um antigo, a base',
    () async {
      final current = makeProject(tempDir(addTearDown));
      await api.describe(project: current);
      expect(runner.calls.last.command.sublist(1, 4), [
        '--root',
        current.workspace,
        'describe',
      ]);
      final old = makeProject(tempDir(addTearDown), legacy: true);
      await api.describe(project: old);
      expect(
        runner.calls.last.command,
        containsAllInOrder(['describe', '--base', api.baseFolder]),
      );
    },
  );

  test('new-project recebe o spec pela entrada, com a versão', () async {
    final answer = await api.newProject({
      'name': 'Meu Projeto',
      'target': 'fpga',
    }, root.path);
    final call = runner.calls.single;
    expect(
      call.command,
      containsAllInOrder([
        'new-project',
        '--spec',
        '-',
        '--dir',
        root.path,
        '--base',
        api.baseFolder,
      ]),
    );
    expect(call.json, {
      'schema_version': 1,
      'name': 'Meu Projeto',
      'target': 'fpga',
    });
    expect(answer.value.slug, 'meu-projeto');
  });

  test('show, check e apply sobre o espaço de trabalho do projeto', () async {
    final project = makeProject(tempDir(addTearDown));
    final view = await api.show(project);
    expect((await api.check(project)).value, isTrue);
    final result = await api.apply(
      project,
      const [
        Change.set(['memory', 'data', 0, 'size'], '32M'),
        Change.delete(['peripherals', 'LEDR']),
      ],
      revision: view.value.revision,
      dryRun: true,
    );
    expect(result.value.applied, isFalse);
    expect(
      result.value.derived,
      contains(equals(['reserved', 'tohost', 'base'])),
    );
    final call = runner.calls.last;
    expect(
      call.command,
      containsAllInOrder([
        '--root',
        project.workspace,
        'platform',
        'apply',
        '--platform',
        'src/cyclone-v/meu-projeto/platform.yaml',
        '--changes',
        '-',
        '--dry-run',
      ]),
    );
    expect(call.command, isNot(contains('--generate')));
    expect(call.mounts, [project.folder]);
    expect(call.json, {
      'schema_version': 1,
      'revision': view.value.revision,
      'derive': true,
      'changes': [
        {
          'op': 'set',
          'path': ['memory', 'data', 0, 'size'],
          'value': '32M',
        },
        {
          'op': 'delete',
          'path': ['peripherals', 'LEDR'],
        },
      ],
    });
  });
}
