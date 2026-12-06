/// O Zifencei que a memória de instruções no barramento obriga, com o Tools de
/// verdade: o app liga a extensão sozinho e o `platform check` não acusa a
/// V-I2. Fica pulado sem `PAPP_E2E=1`. Para uma base já copiada,
/// `PAPP_E2E_BASE_FOLDER` (a pasta `base`).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/memory_types.dart';
import 'package:platform_app/src/project.dart';
import 'package:platform_app/src/project_create.dart';
import 'package:platform_app/src/required_extensions.dart';
import 'package:platform_app/src/tools/api.dart';

import 'e2e_support.dart';

void main() {
  final env = Platform.environment;

  test(
    'DE2-115: instruções na SDRAM ligam o Zifencei e o check passa',
    () async {
      final root = Directory.systemTemp.createTempSync('platformapp-e2e-');
      addTearDown(() => root.deleteSync(recursive: true));
      final api = e2eApi(root);
      final own = env['PAPP_E2E_BASE_FOLDER'];
      if (own != null && own.isNotEmpty) api.baseFolder = own;
      final operation = Operation(onLog: (_) {});
      if (!(await api.baseStatus()).present) {
        await api.baseFetch(operation: operation);
      }
      final description = (await api.describe(board: 'de2-115')).value;
      final board = description.board('de2-115')!;

      final projects = p.join(root.path, 'projetos');
      final draft = await ProjectDraft.start(
        api,
        {'name': 'Zifencei', 'target': 'fpga', 'board': 'de2-115'},
        projects,
        operation: operation,
      );
      final pending = draft.pending..freeDataBase = description.dataFreeBase;
      applyNewProjectDefaults(pending, board);
      // Sem nada no barramento o padrão não pede o Zifencei.
      syncRequiredExtensions(pending);
      expect(requiredExtensions(pending.current), isEmpty);

      // A primeira de instruções vai para o chip da placa, no barramento.
      setMemoryType(pending, board, 'instructions', 'sdram');
      arrange(pending, board);
      expect(requiredExtensions(pending.current).keys, ['Zifencei']);
      syncRequiredExtensions(pending);
      final extensions = [
        for (final e in pending.current['core']['extensions'] as List) '$e',
      ];
      expect(extensions, contains('Zifencei'));

      final made = await draft.finish(api, projects, operation: operation);
      expect(made.generationError, isNull);
      final opened = Project.open(made.folder);
      expect((await api.check(opened)).value, isTrue);
    },
    skip: env['PAPP_E2E'] != '1'
        ? 'defina PAPP_E2E=1 (precisa de Docker)'
        : false,
    timeout: const Timeout(Duration(minutes: 30)),
  );
}
