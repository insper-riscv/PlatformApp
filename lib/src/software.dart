/// A aplicação C, C++ ou Rust do projeto, pelo SDK da base `Platform`, que fica
/// em `hardware/Platform/sdk`.
library;

import 'dart:io';

import 'package:material_ui/material_ui.dart';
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

bool hasSoftware(Project project) =>
    File(p.join(project.folder, 'rv32.toml')).existsSync();

String _script(Project project, String name) =>
    p.join(project.workspace, 'Platform', 'sdk', 'scripts', name);

/// As operações do SDK, que rodam na mesma imagem do Tools.
class SoftwareSdk {
  const SoftwareSdk(this.runner);

  final ToolsRunner runner;

  static const _timeout = Duration(minutes: 15);

  /// Cria a aplicação na pasta do projeto e gera os drivers.
  Future<RunResult> create(
    Project project,
    SoftwareLanguage language, {
    Operation? operation,
  }) async {
    final reason = sdkUnavailable(project);
    if (reason != null) return RunResult(2, '', reason);
    final created = await _run(project, [
      'bash',
      _script(project, 'rv32-new'),
      language.argument,
      project.folder,
    ], operation);
    if (!created.ok) return created;
    return refresh(project, operation: operation);
  }

  /// Gera de novo os drivers a partir do `platform.yaml`. Um projeto antigo
  /// usa o SDK que o app instalou no checkout dele.
  Future<RunResult> refresh(Project project, {Operation? operation}) async {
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
      ['bash', script, '--project', project.folder, 'drivers'],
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

class SoftwareLanguagePicker extends StatelessWidget {
  const SoftwareLanguagePicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final SoftwareLanguage value;
  final ValueChanged<SoftwareLanguage>? onChanged;

  @override
  Widget build(BuildContext context) =>
      DropdownButtonFormField<SoftwareLanguage>(
        key: const ValueKey('software-language'),
        initialValue: value,
        decoration: const InputDecoration(labelText: 'Software da aplicação'),
        items: [
          for (final language in SoftwareLanguage.values)
            DropdownMenuItem(value: language, child: Text(language.label)),
        ],
        onChanged: onChanged == null
            ? null
            : (language) {
                if (language != null) onChanged!(language);
              },
      );
}
