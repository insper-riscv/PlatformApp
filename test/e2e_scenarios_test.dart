/// Os projetos que as páginas montam, aplicados, gerados e conferidos pelo
/// Tools de verdade. Pulado sem `PAPP_E2E=1`. `PAPP_E2E_BASE` aponta uma
/// Platform ainda não publicada e `PLATFORMAPP_TOOLS_IMAGE` a imagem.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/memory_types.dart';
import 'package:platform_app/src/project.dart';
import 'package:platform_app/src/project_create.dart';
import 'package:platform_app/src/quartus.dart';
import 'package:platform_app/src/software.dart';
import 'package:platform_app/src/tools/api.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/tools/envelope.dart';
import 'package:platform_app/src/tools/models.dart';

import 'e2e_support.dart';

typedef _Edit = void Function(PendingDocument pending, BoardInfo board);

void main() {
  final env = Platform.environment;
  final skip = env['PAPP_E2E'] != '1'
      ? 'defina PAPP_E2E=1 (precisa de Docker e rede)'
      : false;
  late Directory root;
  late String projects;
  late ToolsApi api;
  final log = <String>[];
  late Operation operation;

  setUpAll(() async {
    if (skip != false) return;
    // `PAPP_E2E_KEEP` guarda os projetos para olhar depois.
    root = env['PAPP_E2E_KEEP'] != null
        ? (Directory(env['PAPP_E2E_KEEP']!)..createSync(recursive: true))
        : Directory.systemTemp.createTempSync('platformapp-cenarios-');
    projects = p.join(root.path, 'projetos');
    api = e2eApi(root);
    operation = Operation(onLog: log.add);
    if (!(await api.baseStatus()).present) {
      await api.baseFetch(operation: operation);
    }
  });

  tearDownAll(() {
    if (skip != false || env['PAPP_E2E_KEEP'] != null) return;
    root.deleteSync(recursive: true);
  });

  setUp(log.clear);

  Future<Project> create(
    String name, {
    String? board = 'de0-cv',
    String target = 'fpga',
  }) async {
    final draft = await ProjectDraft.start(
      api,
      {'name': name, 'target': target, 'board': ?board, 'software': true},
      projects,
      operation: operation,
    );
    final made = await draft.finish(api, projects, operation: operation);
    expect(made.generationError, isNull);
    return Project.open(made.folder);
  }

  Future<(BaseDescription, BoardInfo)> described(Project project) async {
    final d = (await api.describe(
      project: project,
      board: project.board,
    )).value;
    return (
      d,
      boardWithChipSizes(d.board(project.board)!, project.chipsFolder),
    );
  }

  Future<List<Problem>> apply(Project project, _Edit edit) async {
    final (_, board) = await described(project);
    final shown = (await api.show(project)).value;
    final pending = PendingDocument(shown.document);
    edit(pending, board);
    try {
      final answer = await api.apply(
        project,
        pending.changes,
        revision: shown.revision,
        generate: true,
        operation: operation,
      );
      expect(answer.value.applied, isTrue);
      return answer.problems;
    } on ToolsError catch (e) {
      fail(
        'apply: ${e.message}\n${e.problems.map(problemText).join('\n')}\n'
        '${pending.changes.map((c) => c.toJson()).join('\n')}',
      );
    }
  }

  /// `platform check` e `board generate`.
  Future<void> verify(Project project) async {
    final checked = await api.check(project);
    expect(
      checked.value,
      isTrue,
      reason: checked.problems.map(problemText).join('\n'),
    );
    final result = await api.runner.run(
      [
        '--root',
        project.workspace,
        'board',
        'generate',
        '--platform',
        project.platformRelative,
        '--out',
        p.join(project.workspace, 'build', 'e2e-board'),
      ],
      cwd: project.workspace,
      mounts: [project.folder],
      timeout: Timeouts.generate,
    );
    expect(result.ok, isTrue, reason: '${result.out}${result.err}');
  }

  /// O que os botões Compilar, Rodar no Spike e Simular fazem.
  Future<void> program(Project project, List<String> args) async {
    final result = await api.runner.run(
      [
        '--root',
        project.workspace,
        '--config',
        p.relative(project.configFile, from: project.workspace),
        ...args,
      ],
      cwd: project.workspace,
      mounts: [project.folder],
      timeout: const Duration(minutes: 30),
    );
    expect(result.ok, isTrue, reason: '$args\n${result.out}${result.err}');
  }

  Future<void> compileAndSpike(Project project) async {
    await program(project, ['compile', '--emit', 'mif']);
    expect(boardPrograms(project), isNotEmpty);
    await program(project, ['spike-run']);
  }

  Future<Map<String, dynamic>> memory(Project project) async =>
      (await api.show(project)).value.document['memory']
          as Map<String, dynamic>;

  void scenario(String name, Future<void> Function() body) => test(
    name,
    body,
    skip: skip,
    timeout: const Timeout(Duration(minutes: 40)),
  );

  scenario('padrão: cria, confere, gera, compila e roda no Spike', () async {
    final project = await create('padrao');
    await verify(project);
    await compileAndSpike(project);
  });

  scenario('menu no Core, motor na SDRAM e dados na mesma SDRAM', () async {
    final project = await create('doom');
    await apply(project, (d, board) {
      setMemoryType(d, board, 'instructions', 'onchip');
      d.set(['memory', 'instructions', 0, 'size'], '60K');
      arrange(d, board);
      addMemory(d, board, 'instructions');
      setMemoryType(d, board, 'instructions', 'sdram', index: 1);
      setChipShare(d, board, 'sdram', 8 << 20);
    });
    final written = await memory(project);
    final instructions = written['instructions'] as List;
    expect(
      [for (final m in instructions) (m as Map)['type']],
      ['onchip', 'sdram'],
    );
    expect((instructions.first as Map).containsKey('cache'), isFalse);
    expect((instructions.last as Map)['cache'], isNotNull);
    expect(((written['data'] as List).single as Map)['size'], '56M');
    await verify(project);
    await compileAndSpike(project);
  });

  scenario('várias de dados na DE2-115: SDRAM, SRAM e blocos', () async {
    final project = await create('dados', board: 'de2-115');
    await apply(project, (d, board) {
      addMemory(d, board, 'data');
      setMemoryType(d, board, 'data', 'sram', index: 1);
      addMemory(d, board, 'data');
    });
    expect(
      [
        for (final m in (await memory(project))['data'] as List)
          (m as Map)['type'],
      ],
      ['sdram', 'sram', 'emulated'],
    );
    await verify(project);
    await compileAndSpike(project);
  });

  scenario('dados dentro do Core junto da SDRAM, com cache e fetch', () async {
    final project = await create('core-dados');
    await apply(project, (d, board) {
      addMemory(d, board, 'data');
      setMemoryType(d, board, 'data', 'onchip', index: 1);
    });
    await verify(project);
    await compileAndSpike(project);
    // O bloco do Core na frente: a cache vai para a SDRAM.
    await apply(project, (d, board) {
      setMemoryType(d, board, 'data', 'onchip');
      setMemoryType(d, board, 'data', 'sdram', index: 1);
      d.set(['memory', 'data', 0, 'fetch'], true);
      arrange(d, board);
    });
    final data = (await memory(project))['data'] as List;
    expect((data.first as Map).containsKey('cache'), isFalse);
    expect((data.last as Map)['cache'], isNotNull);
    await verify(project);
    await compileAndSpike(project);
  });

  scenario('SRAM em instruções e dados na DE2-115', () async {
    final project = await create('sram', board: 'de2-115');
    await apply(project, (d, board) {
      setMemoryType(d, board, 'instructions', 'sram');
      setMemoryType(d, board, 'data', 'sram');
    });
    final written = await memory(project);
    expect(((written['data'] as List).single as Map)['offset'], 0);
    await verify(project);
    await compileAndSpike(project);
  });

  scenario('memória em LUTs nos dados e depois nas instruções', () async {
    final project = await create('lut');
    final problems = await apply(project, (d, board) {
      addMemory(d, board, 'data');
      setStorage(d, board, 'data', 1, 'lut');
    });
    expect(problems.map(problemText).join('\n'), contains('V29'));
    await verify(project);
    await apply(project, (d, board) {
      addMemory(d, board, 'instructions');
      setStorage(d, board, 'instructions', 1, 'lut');
    });
    await verify(project);
  });

  scenario('endereço livre com intervalo nas instruções', () async {
    final project = await create('livre');
    await apply(project, (d, board) {
      addMemory(d, board, 'instructions');
      d.set(['memory', 'instructions', 1, 'base'], '0x00100000');
      arrange(d, board);
    });
    final shown = (await api.show(project)).value;
    expect(instructionGap(shown.document, 1), greaterThan(0));
    await verify(project);
    await compileAndSpike(project);
  });

  scenario(
    'periféricos por tipo: UART nos GPIO, GPIO e temporizador',
    () async {
      final project = await create('pinos');
      final (description, board) = await described(project);
      expect(description.peripheralPins, isTrue);
      final free = [
        for (final pin in board.pins)
          if (pin.free && pin.direction == 'inout') pin.name,
      ];
      await apply(project, (d, _) {
        d.set(
          ['peripherals', 'SERIAL'],
          {
            'kind': 'uart',
            'base': 'auto',
            'pins': {'rx': free[0], 'tx': free[1]},
          },
        );
        // Os blocos que o diálogo "Outro, por tipo…" escreve.
        d.set(
          ['peripherals', 'DISPLAYS'],
          {'kind': 'seg_display', 'base': 'auto', 'groups': 'all'},
        );
        d.set(
          ['peripherals', 'TICK'],
          {'kind': 'timer', 'base': 'auto', 'size': 32},
        );
      });
      await verify(project);
      await compileAndSpike(project);
    },
  );

  scenario('migra o projeto do DOOM da DE0-CV para a DE2-115', () async {
    final project = await create('migrar');
    await apply(project, (d, board) {
      setMemoryType(d, board, 'instructions', 'onchip');
      d.set(['memory', 'instructions', 0, 'size'], '60K');
      arrange(d, board);
      addMemory(d, board, 'instructions');
      setMemoryType(d, board, 'instructions', 'sdram', index: 1);
    });
    final to = p.join(projects, 'migrar-de2-115');
    final dry = await api.migrate(
      project,
      board: 'de2-115',
      to: to,
      dryRun: true,
      operation: operation,
    );
    expect(dry.value.created, isFalse);
    final made = await api.migrate(
      project,
      board: 'de2-115',
      to: to,
      operation: operation,
    );
    expect(made.value.created, isTrue);
    final migrated = Project.open(made.value.project);
    var shown = (await api.show(migrated)).value;
    printOnFailure(
      shown.pending.map((i) => '${i.id}: ${i.message}').join('\n'),
    );
    if (shown.pending.isNotEmpty) {
      // O que o app faz ao aceitar a primeira opção de cada pendência.
      await api.apply(
        migrated,
        [
          for (final item in shown.pending)
            ...?item.options.firstOrNull?.changes,
        ],
        revision: shown.revision,
        resolve: [for (final item in shown.pending) item.id],
        generate: true,
        operation: operation,
      );
      shown = (await api.show(migrated)).value;
      expect(shown.pending.where((i) => i.blocking), isEmpty);
    }
    await verify(migrated);
    // O migrador do Tools não leva a pasta `tests/` do hardware.
    final programs = Directory(p.join(migrated.workspace, 'tests'));
    if (!programs.existsSync()) {
      final copy = await Process.run('cp', [
        '-r',
        p.join(project.workspace, 'tests'),
        programs.path,
      ]);
      expect(copy.exitCode, 0);
    }
    await compileAndSpike(migrated);
  });

  scenario('C, C++ e Rust num projeto com várias memórias', () async {
    final project = await create('aplicacoes', board: 'de2-115');
    await apply(project, (d, board) {
      addMemory(d, board, 'instructions');
      addMemory(d, board, 'data');
    });
    final sdk = SoftwareSdk(api.runner);
    final failed = <String>[];
    for (final language in SoftwareLanguage.values) {
      final created = await sdk.create(project, language, operation: operation);
      if (!created.ok) {
        failed.add('${language.label} criar: ${created.out}${created.err}');
        continue;
      }
      final folder = softwareFolder(project, language);
      // O `cargo` do Rust vem do Dev Container do programa, não da imagem.
      if (language == SoftwareLanguage.rust) continue;
      for (final command in ['build', 'spike']) {
        final result = await api.runner.runProgram(
          [
            'bash',
            p.join(project.workspace, 'Platform/sdk/scripts/rv32-project'),
            '--project',
            folder,
            command,
          ],
          cwd: project.workspace,
          mounts: [project.folder],
          timeout: const Duration(minutes: 20),
        );
        if (!result.ok) {
          failed.add('${language.label} $command: ${result.out}${result.err}');
          break;
        }
      }
    }
    expect(failed, isEmpty, reason: failed.join('\n---\n'));
  });

  scenario('alvo de simulação: Compilar, Spike e Simular', () async {
    final project = await create('simulado', board: null, target: 'simulation');
    expect((await api.check(project)).value, isTrue);
    await compileAndSpike(project);
    // O botão Simular compila o `hex` antes.
    await program(project, ['compile', '--emit', 'hex']);
    await program(project, ['sim']);
  });

  scenario('alvo ASIC: Spike e Simular', () async {
    final project = await create('chip', board: null, target: 'asic');
    // Os dois botões compilam o `mif` antes.
    await compileAndSpike(project);
    await program(project, ['sim']);
  });
}
