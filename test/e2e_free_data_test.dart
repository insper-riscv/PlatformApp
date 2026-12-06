/// Memórias de dados livres com o Tools de verdade (`limits.data_free_base`):
/// cria um projeto DE2-115 pelas funções do app, põe duas memórias de dados
/// com um buraco, gera, confere e lê o mapa resolvido. Fica pulado sem
/// `PAPP_E2E=1`. Para um Tools ainda não publicado, `PLATFORMAPP_TOOLS_IMAGE`,
/// e, para uma base já copiada, `PAPP_E2E_BASE_FOLDER` (a pasta `base`).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/memory_types.dart';
import 'package:platform_app/src/project.dart';
import 'package:platform_app/src/project_create.dart';
import 'package:platform_app/src/tools/api.dart';
import 'package:platform_app/src/tools/changes.dart';

import 'e2e_support.dart';

void main() {
  final env = Platform.environment;

  test(
    'DE2-115: SDRAM de dados no byte 0 e SRAM mais acima, com buraco',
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
      expect(description.dataFreeBase, isTrue, reason: 'Tools sem o #147');
      expect(description.dataHoles, isTrue);
      final board = description.board('de2-115')!;

      final projects = p.join(root.path, 'projetos');
      final draft = await ProjectDraft.start(
        api,
        {'name': 'Dados Livres', 'target': 'fpga', 'board': 'de2-115'},
        projects,
        operation: operation,
      );
      // O que a página Memória faz com a placa e com o Tools que tem o limit.
      final pending = draft.pending..freeDataBase = true;
      applyNewProjectDefaults(pending, board);
      setMemoryType(pending, board, 'data', 'sdram');
      pending.set(['memory', 'data', 0, 'size'], '64K');
      arrange(pending, board);
      addMemory(pending, board, 'data');
      setMemoryType(pending, board, 'data', 'sram', index: 1);
      pending
        ..set(['memory', 'data', 1, 'size'], '64K')
        ..set(['memory', 'data', 1, 'base'], '0x44000000');
      arrange(pending, board);

      final made = await draft.finish(api, projects, operation: operation);
      expect(made.generationError, isNull);
      final opened = Project.open(made.folder);
      expect((await api.check(opened)).value, isTrue);

      final view = (await api.show(opened)).value;
      final data = view.memories.where((m) => m.side == 'data').toList();
      expect(data, hasLength(2));
      expect(data[0].base, 0x40000000);
      expect(data[1].base, 0x44000000);
      expect(data[1].end, 0x44010000);
      final holes = view.holes('data');
      expect(holes, hasLength(1));
      expect(holes.single.base, 0x40010000);
      expect(holes.single.end, 0x44000000);
      final roles = view.dataRoles!;
      expect(roles.hostWordsAndStack, 1);
      expect(roles.cache, anyOf(0, isNull));

      // Mudar o endereço no editor: o buraco cresce, e o Tools refaz tudo.
      final pendingEdit = PendingDocument(view.document)..freeDataBase = true;
      pendingEdit.set(['memory', 'data', 1, 'base'], '0x48000000');
      final applied = await api.apply(
        opened,
        pendingEdit.changes,
        revision: view.revision,
        generate: true,
        operation: operation,
      );
      expect(applied.value.applied, isTrue);
      expect((await api.check(opened)).value, isTrue);
      final moved = (await api.show(opened)).value;
      expect(moved.holes('data').single.end, 0x48000000);
      expect(moved.dataRoles!.hostWordsAndStack, 1);
    },
    skip: env['PAPP_E2E'] != '1'
        ? 'defina PAPP_E2E=1 (precisa de Docker e do Tools do PR #147)'
        : false,
    timeout: const Timeout(Duration(minutes: 30)),
  );
}
