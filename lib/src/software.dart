/// A aplicação C, C++ ou Rust do projeto, pelo SDK da base `Platform`, que fica
/// em `hardware/Platform/sdk`.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'project.dart';
import 'tools/api.dart';
import 'tools/runner.dart';

enum SoftwareLanguage {
  c('C', 'c'),
  cpp('C++', 'cpp'),
  rust('Rust', 'rust');

  const SoftwareLanguage(this.label, this.argument);
  final String label;

  /// O nome da linguagem nos comandos do SDK.
  final String argument;
}

/// Por que um projeto não ganha uma aplicação, ou null quando ganha.
String? sdkUnavailable(Project project) {
  if (project.legacy) {
    return 'Criar a aplicação não está disponível em projetos no formato '
        'antigo (pasta Insper-RISC-V). Crie um projeto novo para usar C, C++ '
        'ou Rust.';
  }
  if (!File(_script(project, 'rv32-new')).existsSync()) {
    return 'A base Platform deste projeto não tem o SDK '
        '(hardware/Platform/sdk). Atualize a base ou crie um projeto novo.';
  }
  return null;
}

/// Onde fica a aplicação de uma linguagem: uma pasta por linguagem, porque o
/// SDK aceita um programa por pasta.
String softwareFolder(Project project, SoftwareLanguage language) =>
    p.join(project.folder, 'software', language.argument);

bool hasApplication(String folder) =>
    File(p.join(folder, 'rv32.toml')).existsSync();

/// As pastas com aplicação: a da raiz, de projetos anteriores, e as de cada
/// linguagem.
List<String> applicationFolders(Project project) => [
  for (final folder in [
    project.folder,
    for (final language in SoftwareLanguage.values)
      softwareFolder(project, language),
  ])
    if (hasApplication(folder)) folder,
];

bool hasSoftware(Project project) => applicationFolders(project).isNotEmpty;

String _script(Project project, String name) =>
    p.join(project.workspace, 'Platform', 'sdk', 'scripts', name);

/// As operações do SDK, que rodam na mesma imagem do Tools.
class SoftwareSdk {
  const SoftwareSdk(this.runner);

  final ToolsRunner runner;

  static const _timeout = Duration(minutes: 15);

  /// Cria a aplicação em `software/<linguagem>` e gera os drivers dela.
  Future<RunResult> create(
    Project project,
    SoftwareLanguage language, {
    Operation? operation,
  }) async {
    final reason = sdkUnavailable(project);
    if (reason != null) return RunResult(2, '', reason);
    final folder = softwareFolder(project, language);
    final created = await _run(project, [
      'bash',
      _script(project, 'rv32-new'),
      language.argument,
      folder,
    ], operation);
    if (!created.ok) return created;
    return _drivers(project, folder, operation);
  }

  /// Gera de novo os drivers de todas as aplicações a partir do
  /// `platform.yaml`.
  Future<RunResult> refresh(Project project, {Operation? operation}) async {
    final folders = applicationFolders(project);
    var result = RunResult(
      2,
      '',
      sdkUnavailable(project) ?? 'O projeto não tem uma aplicação.',
    );
    for (final folder in folders) {
      result = await _drivers(project, folder, operation);
      if (!result.ok) break;
    }
    return result;
  }

  /// Um projeto antigo usa o SDK que o app instalou no checkout dele.
  Future<RunResult> _drivers(
    Project project,
    String folder,
    Operation? operation,
  ) async {
    final script = project.legacy
        ? p.join(project.workspace, 'scripts', 'rv32-project')
        : _script(project, 'rv32-project');
    if (!File(script).existsSync()) {
      return RunResult(
        2,
        '',
        sdkUnavailable(project) ?? 'Falta o comando do SDK em $script.',
      );
    }
    return _run(
      project,
      ['bash', script, '--project', folder, 'drivers'],
      operation,
      environment: project.legacy
          ? const {
              'UV_PROJECT_ENVIRONMENT': '/tmp/platformapp-sdk-venv',
              'UV_CACHE_DIR': '/tmp/platformapp-uv-cache',
            }
          : const {},
    );
  }

  Future<RunResult> _run(
    Project project,
    List<String> command,
    Operation? operation, {
    Map<String, String> environment = const {},
  }) => runner.runProgram(
    command,
    cwd: project.workspace,
    mounts: [project.folder],
    environment: environment,
    timeout: _timeout,
    cancel: operation?.cancel,
    onLog: operation?.onLog,
  );
}
