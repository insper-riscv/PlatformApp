/// As bibliotecas C e C++ do núcleo de um projeto, pelo
/// `riscv-tools build-libs`: a imagem traz as das variantes mais usadas, e as
/// outras são geradas uma vez no cache do projeto.
library;

import 'dart:io';
import 'dart:math';

import 'project.dart';
import 'software.dart';
import 'tools/api.dart';
import 'tools/envelope.dart';
import 'tools/runner.dart';

/// O que foi feito com as bibliotecas de um projeto.
enum LibrariesState {
  /// Nada a fazer: o projeto não tem aplicação, é do formato antigo ou a
  /// imagem é de um Tools sem o `build-libs`, que traz as bibliotecas prontas.
  notNeeded,

  /// Já estavam na imagem ou no cache do projeto.
  available,

  /// Geradas agora.
  generated,

  /// Faltam, e a imagem ainda não traz o gerador (`libs-build`).
  noGenerator,

  /// Não foi possível conferir ou gerar.
  failed,
}

class LibrariesOutcome {
  const LibrariesOutcome(this.state, [this.message = '']);

  final LibrariesState state;

  /// O que dizer ao usuário; vazio quando não há o que dizer.
  final String message;

  bool get failed => state == LibrariesState.failed;
}

/// Confere e gera as bibliotecas na mesma imagem do Tools. O cache é o padrão
/// do Tools, `build/libs` sob o espaço de trabalho (`hardware/`).
class ProjectLibraries {
  const ProjectLibraries(this.runner);

  final ToolsRunner runner;

  /// Quanto a primeira geração costuma levar, com [_cpus] núcleos.
  static const estimate = Duration(minutes: 2);

  static const _cpus = 4;
  static const _checkTimeout = Duration(minutes: 5);
  static const _buildTimeout = Duration(minutes: 30);

  /// Gera as bibliotecas do núcleo de [project] se nem a imagem nem o cache as
  /// têm. [onGenerating] avisa que a geração, demorada, vai começar. Não lança:
  /// a falha volta no resultado.
  Future<LibrariesOutcome> ensure(
    Project project, {
    Operation? operation,
    void Function()? onGenerating,
  }) async {
    const nothing = LibrariesOutcome(LibrariesState.notNeeded);
    if (project.legacy || !hasSoftware(project)) return nothing;
    try {
      final found = await _buildLibs(project, operation, dryRun: true);
      final data = found.data;
      if (data['source'] == 'image' || data['folder'] != null) {
        return const LibrariesOutcome(LibrariesState.available);
      }
      onGenerating?.call();
      final made = await _buildLibs(project, operation, dryRun: false);
      return LibrariesOutcome(
        LibrariesState.generated,
        'Bibliotecas C e C++ de ${made.data['march']}/${made.data['mabi']} '
        'geradas.',
      );
    } on ToolsError catch (e) {
      if (e.code == 'unsupported_tools' &&
          e.log.contains("invalid choice: 'build-libs'")) {
        return nothing;
      }
      if (e.message.endsWith('libs-build was not found')) {
        return const LibrariesOutcome(
          LibrariesState.noGenerator,
          'Esta imagem dev_tools ainda não gera as bibliotecas C e C++ deste '
          'núcleo: o programa usa as que ela traz. Atualize a imagem em '
          'Configurações.',
        );
      }
      return LibrariesOutcome(
        LibrariesState.failed,
        [
          'As bibliotecas C e C++ não foram geradas: ${e.message}',
          ..._causes(e.log),
          'O app tenta de novo no próximo Salvar ou Gerar.',
        ].join('\n'),
      );
    }
  }

  /// O que o gerador disse no stderr sobre a falha.
  static Iterable<String> _causes(String log) => log
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.startsWith('libs-build: '));

  Future<Reply> _buildLibs(
    Project project,
    Operation? operation, {
    required bool dryRun,
  }) async => parseReply(
    await runner.runProgram(
      [
        'riscv-tools',
        '--root',
        project.workspace,
        'build-libs',
        '--platform',
        project.platformRelative,
        if (dryRun) '--dry-run',
        '--json',
      ],
      cwd: project.workspace,
      mounts: [project.folder],
      cpus: dryRun ? 2 : min(_cpus, Platform.numberOfProcessors),
      timeout: dryRun ? _checkTimeout : _buildTimeout,
      cancel: operation?.cancel,
      onLog: operation?.onLog,
    ),
  );
}
