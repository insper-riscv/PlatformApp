import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/software.dart';

import 'support.dart';

void main() {
  test(
    'exporta com os caminhos como argumentos e limpa os temporários',
    () async {
      final root = Directory.systemTemp.createTempSync('project with spaces ');
      addTearDown(() => root.deleteSync(recursive: true));
      final project = makeProject(root, legacy: true);
      var archived = false;
      final runner = FakeRunner((call, _, _) {
        archived = File(call.command[3]).readAsBytesSync().length == 3;
        return fixtureResult('check');
      });
      final result = await SoftwareSdk(runner).createFromBundle(
        project,
        SoftwareLanguage.rust,
        Uint8List.fromList([1, 2, 3]),
      );
      expect(result.ok, isTrue);
      expect(archived, isTrue);
      final call = runner.calls.single;
      expect(
        call.command,
        containsAllInOrder([
          'create',
          '--hardware-root',
          project.workspace,
          '--platform',
          project.platformRelative,
          '--language',
          'rust',
        ]),
      );
      expect(call.mounts, contains(project.folder));
      expect(File(call.command[3]).existsSync(), isFalse);
    },
  );

  test('atualizar usa o SDK incluído no próprio projeto', () async {
    final project = makeProject(tempDir(addTearDown), legacy: true);
    final runner = FakeRunner();
    await SoftwareSdk(runner).refresh(project);
    final call = runner.calls.single;
    expect(call.command, [
      'bash',
      '${project.workspace}/scripts/rv32-project',
      '--project',
      project.folder,
      'drivers',
    ]);
    expect(call.environment['UV_PROJECT_ENVIRONMENT'], startsWith('/tmp/'));
  });

  test('num projeto no formato atual o SDK não roda e diz por quê', () async {
    final project = makeProject(tempDir(addTearDown));
    final runner = FakeRunner();
    final sdk = SoftwareSdk(runner);
    expect((await sdk.refresh(project)).err, sdkUnavailable);
    expect(
      (await sdk.createFromBundle(
        project,
        SoftwareLanguage.c,
        Uint8List(0),
      )).ok,
      isFalse,
    );
    expect(runner.calls, isEmpty);
  });
}
