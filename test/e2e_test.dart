/// Cria, confere e edita um projeto com o Docker e o Tools de verdade. Fica
/// pulado sem `PAPP_E2E=1`. Com `PAPP_E2E_VENV`, usa o Tools desse ambiente
/// (montado no contêiner, com o código em `PAPP_E2E_TOOLS`) em vez do que a
/// imagem traz.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/memory_types.dart';
import 'package:platform_app/src/project.dart';
import 'package:platform_app/src/project_create.dart';
import 'package:platform_app/src/software.dart';
import 'package:platform_app/src/tools/api.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/tools/envelope.dart';
import 'package:platform_app/src/tools/runner.dart';

/// Só um contêiner pesado por vez nesta máquina: o `run` espera os outros.
Future<Process> _oneAtATime(String executable, List<String> args) async {
  while (args.first == 'run') {
    final busy = await Process.run('docker', [
      'ps',
      '-q',
      '--filter',
      'name=papp',
    ]);
    final tools = await Process.run('docker', [
      'ps',
      '-q',
      '--filter',
      'ancestor=$toolsImage',
    ]);
    if ('${busy.stdout}${tools.stdout}'.trim().isEmpty) break;
    await Future<void>.delayed(const Duration(seconds: 5));
  }
  return Process.start(executable, args);
}

void main() {
  final env = Platform.environment;
  final venv = env['PAPP_E2E_VENV'];

  test(
    'base, describe, new-project, show, check, apply e cancelamento',
    () async {
      final root = Directory.systemTemp.createTempSync('platformapp-e2e-');
      addTearDown(() => root.deleteSync(recursive: true));
      final api = ToolsApi(
        ToolsRunner(
          start: _oneAtATime,
          memory: '4g',
          environment: {
            if (venv != null)
              'PATH':
                  '$venv/bin:${env['PAPP_E2E_PATH'] ?? '/usr/local/bin:/usr/bin:/bin'}',
          },
          mounts: [?venv, ?env['PAPP_E2E_TOOLS'], ?env['PAPP_E2E_PYTHON']],
        ),
        baseFolder: p.join(root.path, 'cache', 'base'),
        // Uma base que ainda não foi publicada, numa pasta ou noutro remoto.
        source: env['PAPP_E2E_BASE'] ?? '',
      );
      final log = <String>[];
      final operation = Operation(onLog: log.add);

      expect((await api.baseStatus()).present, isFalse);
      expect((await api.baseFetch(operation: operation)).present, isTrue);
      final description = (await api.describe(board: 'de0-cv')).value;
      expect(description.boards, isNotEmpty);

      final projects = p.join(root.path, 'projetos');
      final spec = {'name': 'Meu Projeto', 'target': 'fpga', 'board': 'de0-cv'};
      final draft = await ProjectDraft.start(
        api,
        spec,
        projects,
        operation: operation,
      );
      draft.pending.set(
        ['core', 'extensions'],
        ['Zifencei', 'M', 'Zicntr', 'Zihintpause'],
      );
      // O que as páginas fazem: ofertas da placa, cache e tamanho da RAM.
      for (final offer in description.board('de0-cv')!.peripherals) {
        if (const {'ledr', 'kbd'}.contains(offer.name)) {
          draft.pending.set(['peripherals', offer.key], offer.block);
        }
      }
      draft.pending.set(['memory', 'data', 0, 'size'], '32M');
      draft.pending.delete(['memory', 'data', 0, 'cache']);
      final made = await draft.finish(api, projects, operation: operation);
      expect(made.generationError, isNull);
      // As três linguagens lado a lado, cada uma com os seus drivers.
      final sdk = SoftwareSdk(api.runner);
      for (final language in SoftwareLanguage.values) {
        final result = await sdk.create(
          Project.open(made.folder),
          language,
          operation: operation,
        );
        expect(result.ok, isTrue, reason: '${result.out}${result.err}');
      }
      expect(applicationFolders(Project.open(made.folder)), hasLength(3));
      final project = Project.open(made.folder);
      // O projeto movido da pasta provisória não guarda o caminho dela.
      final grep = await Process.run('grep', [
        '-rIl',
        '--exclude-dir=.git',
        '.criando-',
        made.folder,
      ]);
      expect(grep.stdout, isEmpty);
      final git = await Process.run('git', [
        '-C',
        project.workspace,
        'submodule',
        'status',
      ]);
      expect(git.exitCode, 0);
      final view = (await api.show(project)).value;
      expect((await api.check(project)).value, isTrue);
      final applied = await api.apply(
        project,
        const [
          Change.delete(['peripherals', 'LEDR']),
        ],
        revision: view.revision,
        generate: true,
        operation: operation,
      );
      expect(applied.value.applied, isTrue);
      expect(log.where((l) => l.startsWith('==>')), isNotEmpty);

      // A chave dos bancos A/B: desliga e religa (Tools 1.55.0).
      for (final change in const [
        Change.delete(['flash', 'banks']),
        Change.set(['flash', 'banks'], 'auto'),
      ]) {
        final turned = await api.apply(
          project,
          [change],
          revision: (await api.show(project)).value.revision,
          generate: true,
          operation: operation,
        );
        expect(turned.value.applied, isTrue);
        expect((await api.check(project)).value, isTrue);
      }

      // A troca de tipo das memórias, como a página Memória a pede.
      final board = description.board('de0-cv')!;
      for (final (side, type) in const [
        ('instructions', 'sdram'),
        ('data', 'onchip'),
        ('instructions', 'onchip'),
        ('data', 'sdram'),
        ('instructions', 'emulated'),
      ]) {
        final shown = (await api.show(project)).value;
        final pending = PendingDocument(shown.document);
        setMemoryType(pending, board, side, type);
        final turned = await api.apply(
          project,
          pending.changes,
          revision: shown.revision,
          generate: true,
          operation: operation,
        );
        expect(turned.value.applied, isTrue, reason: '$side: $type');
        expect((await api.check(project)).value, isTrue);
      }

      // Várias memórias de instrução, só com o Tools e a base que as aceitam
      // (Tools 1.57.0 e a Platform com o mem_range_decoder).
      final support = severalMemories(
        (await api.show(project)).value.toolsVersion,
        decoder: project.hasRangeDecoder,
      );
      // Uma base dada de fora é a que tem o decodificador: ali não se pula.
      if (env['PAPP_E2E_BASE'] != null) {
        expect(support, SeveralMemories.supported);
      }
      if (support == SeveralMemories.supported) {
        for (final (step, edit) in <(String, void Function(PendingDocument))>[
          ('duas', (d) => addInstructionMemory(d, board)),
          (
            'três, com a SDRAM',
            (d) {
              addInstructionMemory(d, board);
              setInstructionType(d, board, 2, 'sdram');
            },
          ),
          (
            'dados emulados',
            (d) => setMemoryType(d, board, 'data', 'emulated'),
          ),
          ('dados na SDRAM', (d) => setMemoryType(d, board, 'data', 'sdram')),
          ('sem a do meio', (d) => removeInstructionMemory(d, board, 1)),
          ('uma só', (d) => removeInstructionMemory(d, board, 1)),
        ]) {
          final shown = (await api.show(project)).value;
          final pending = PendingDocument(shown.document);
          edit(pending);
          final turned = await api.apply(
            project,
            pending.changes,
            revision: shown.revision,
            generate: true,
            operation: operation,
          );
          expect(turned.value.applied, isTrue, reason: step);
          expect((await api.check(project)).value, isTrue, reason: step);
        }
      } else {
        printOnFailure('Várias memórias de instrução: $support, não testadas.');
      }

      final cancel = CancelToken();
      final creating = ProjectDraft.start(
        api,
        {...spec, 'name': 'cancelado'},
        projects,
        operation: Operation(cancel: cancel, onLog: (_) => cancel.cancel()),
      );
      await expectLater(
        creating,
        throwsA(isA<ToolsError>().having((e) => e.code, 'code', 'cancelled')),
      );
      expect(
        [for (final e in Directory(projects).listSync()) p.basename(e.path)],
        ['meu-projeto'],
      );
      final left = await Process.run('docker', [
        'ps',
        '-q',
        '--filter',
        'name=platformapp-',
      ]);
      expect(left.stdout, isEmpty);
    },
    skip: env['PAPP_E2E'] != '1'
        ? 'defina PAPP_E2E=1 (precisa de Docker e rede)'
        : false,
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
