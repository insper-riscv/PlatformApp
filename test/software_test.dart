import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/software.dart';
import 'package:platform_app/src/tools/runner.dart';

import 'support.dart';

void main() {
  test('cria a aplicação na pasta do projeto e gera os drivers', () async {
    final root = Directory.systemTemp.createTempSync('project with spaces ');
    addTearDown(() => root.deleteSync(recursive: true));
    final project = makeProject(root, sdk: true);
    final runner = FakeRunner();
    final result = await SoftwareSdk(runner)
        .create(project, SoftwareLanguage.cpp);
    expect(result.ok, isTrue);
    final scripts = p.join(project.workspace, 'Platform', 'sdk', 'scripts');
    expect(runner.calls.map((call) => call.command), [
      [
        'bash',
        p.join(scripts, 'rv32-new'),
        'cpp',
        softwareFolder(project, SoftwareLanguage.cpp),
      ],
      [
        'bash',
        p.join(scripts, 'rv32-project'),
        '--project',
        softwareFolder(project, SoftwareLanguage.cpp),
        'drivers',
      ],
    ]);
    for (final call in runner.calls) {
      expect(call.mounts, [project.folder]);
      expect(call.cwd, project.workspace);
    }
  });

  test('sem criar a aplicação, não tenta gerar os drivers', () async {
    final project = makeProject(tempDir(addTearDown), sdk: true);
    final runner = FakeRunner((_, _, _) => RunResult(1, '', 'não sobrescrevo'));
    final result = await SoftwareSdk(runner)
        .create(project, SoftwareLanguage.c);
    expect(result.err, 'não sobrescrevo');
    expect(runner.calls, hasLength(1));
  });

  test('uma base sem o SDK não roda nada e diz por quê', () async {
    final project = makeProject(tempDir(addTearDown));
    final runner = FakeRunner();
    final sdk = SoftwareSdk(runner);
    expect(sdkUnavailable(project), contains('hardware/Platform/sdk'));
    final created = await sdk.create(project, SoftwareLanguage.rust);
    expect(created.err, sdkUnavailable(project));
    expect((await sdk.refresh(project)).ok, isFalse);
    expect(runner.calls, isEmpty);
  });

  test('atualiza os drivers de cada linguagem que o projeto tem', () async {
    final project = makeProject(tempDir(addTearDown), sdk: true);
    for (final language in [SoftwareLanguage.c, SoftwareLanguage.rust]) {
      final folder = Directory(softwareFolder(project, language))
        ..createSync(recursive: true);
      File(p.join(folder.path, 'rv32.toml')).writeAsStringSync('');
    }
    final runner = FakeRunner();
    await SoftwareSdk(runner).refresh(project);
    expect(
      [for (final call in runner.calls) call.command[3]],
      [
        softwareFolder(project, SoftwareLanguage.c),
        softwareFolder(project, SoftwareLanguage.rust),
      ],
    );
  });

  test('um projeto antigo atualiza com o SDK que já tem', () async {
    final project = makeProject(
      tempDir(addTearDown),
      legacy: true,
      sdk: true,
      software: true,
    );
    final runner = FakeRunner();
    final sdk = SoftwareSdk(runner);
    expect(sdkUnavailable(project), contains('formato antigo'));
    expect((await sdk.create(project, SoftwareLanguage.c)).ok, isFalse);
    expect(runner.calls, isEmpty);
    await sdk.refresh(project);
    final call = runner.calls.single;
    expect(call.command, [
      'bash',
      p.join(project.workspace, 'scripts', 'rv32-project'),
      '--project',
      project.folder,
      'drivers',
    ]);
    expect(call.environment['UV_PROJECT_ENVIRONMENT'], startsWith('/tmp/'));
  });
}
