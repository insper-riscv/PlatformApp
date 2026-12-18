/// As bibliotecas sob demanda com o `build-libs` de verdade e o `libs-build`
/// falso de `tool/fake_libs_build.sh`: gera uma vez e depois acha no cache.
/// Fica pulado sem `PAPP_E2E=1`, e precisa de uma imagem com o Tools 2.3.0.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/libraries.dart';
import 'package:platform_app/src/tools/runner.dart';

import 'e2e_support.dart';
import 'support.dart';

void main() {
  test(
    'gera o que falta uma vez e reaproveita o cache do projeto',
    () async {
      final root = Directory.systemTemp.createTempSync('platformapp-e2e-');
      addTearDown(() => root.deleteSync(recursive: true));
      final project = makeProject(root, software: true);
      File(project.platformFile).writeAsStringSync(
        'core:\n  xlen: 32\n  base: I\n  extensions: [M, Zca, Zcb, Zcmp]\n',
      );
      final bin = Directory(p.join(root.path, 'bin'))..createSync();
      final fake = p.join(bin.path, 'libs-build');
      File('tool/fake_libs_build.sh').copySync(fake);

      final runner = ToolsRunner(
        start: oneAtATime,
        memory: '4g',
        environment: {
          'PATH':
              '${bin.path}:/opt/riscv-foundation/riscv32-elf/bin:'
              '/usr/local/bin:/usr/bin:/bin',
        },
        mounts: [bin.path],
      );
      final libraries = ProjectLibraries(runner);
      var generations = 0;
      final first = await libraries.ensure(
        project,
        onGenerating: () => generations++,
      );
      expect(first.state, LibrariesState.generated, reason: first.message);
      final second = await libraries.ensure(
        project,
        onGenerating: () => generations++,
      );
      expect(second.state, LibrariesState.available, reason: second.message);
      expect(generations, 1);
      expect(
        Directory(p.join(project.workspace, 'build', 'libs'))
            .listSync()
            .whereType<Directory>(),
        hasLength(1),
      );
    },
    skip: Platform.environment['PAPP_E2E'] != '1'
        ? 'defina PAPP_E2E=1 (precisa de Docker)'
        : false,
    timeout: const Timeout(Duration(minutes: 30)),
  );
}
