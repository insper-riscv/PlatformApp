/// A aplicação C/Rust do SDK embutido. O SDK ainda espera o checkout do
/// Insper-RISC-V, por isso só vale nos projetos antigos.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'project.dart';
import 'tools/api.dart';
import 'tools/runner.dart';

enum SoftwareLanguage {
  c('C'),
  rust('Rust');

  const SoftwareLanguage(this.label);
  final String label;
}

/// Por que um projeto no formato atual não tem a aplicação C/Rust.
const sdkUnavailable =
    'A aplicação C/Rust para o VS Code ainda não está disponível para projetos '
    'no formato atual: o SDK embutido no app espera o checkout do Insper-RISC-V '
    '(boards/, base/ e src/simulation/modular na raiz) e ainda não foi levado '
    'para a Platform. Para programas em C, use a aba Programas.';

bool hasSoftware(Project project) =>
    File(p.join(project.folder, 'rv32.toml')).existsSync();

/// As operações do SDK, que rodam na mesma imagem do Tools.
class SoftwareSdk {
  const SoftwareSdk(this.runner);

  final ToolsRunner runner;

  static const _timeout = Duration(minutes: 15);

  Future<RunResult> create(
    Project project,
    SoftwareLanguage language, {
    Operation? operation,
  }) async {
    try {
      final data = await rootBundle.load('assets/sdk-workspace.tar.gz');
      return await createFromBundle(
        project,
        language,
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        operation: operation,
      );
    } on Exception catch (error) {
      return RunResult(1, '', 'Não foi possível criar o software: $error');
    }
  }

  /// O pacote é copiado só para o checkout deste projeto.
  Future<RunResult> createFromBundle(
    Project project,
    SoftwareLanguage language,
    Uint8List bundle, {
    Operation? operation,
  }) async {
    if (!project.legacy) return RunResult(2, '', sdkUnavailable);
    final temporary = await Directory.systemTemp.createTemp('platformapp-sdk-');
    try {
      final archive = File(p.join(temporary.path, 'sdk.tar.gz'));
      await archive.writeAsBytes(bundle);
      final destination = p.join(temporary.path, 'unpacked');
      const bootstrap = r'''
import pathlib, subprocess, sys, tarfile
archive, destination = sys.argv[1:3]
with tarfile.open(archive) as bundle:
    bundle.extractall(destination, filter="data")
sdk = pathlib.Path(destination) / "sdk"
raise SystemExit(subprocess.call([sys.executable, str(sdk / ".sdk/export_workspace.py"), sys.argv[3], "--sdk-source", str(sdk), *sys.argv[4:]]))
''';
      return await runner.runProgram(
        [
          'python3',
          '-c',
          bootstrap,
          archive.path,
          destination,
          'create',
          '--project-root',
          project.folder,
          '--hardware-root',
          project.workspace,
          '--platform',
          project.platformRelative,
          '--language',
          language.name,
        ],
        cwd: project.workspace,
        mounts: [project.folder, temporary.path],
        timeout: _timeout,
        cancel: operation?.cancel,
        onLog: operation?.onLog,
      );
    } on FileSystemException catch (e) {
      return RunResult(
        1,
        '',
        'Não foi possível preparar o projeto: ${e.message}',
      );
    } finally {
      await temporary.delete(recursive: true);
    }
  }

  Future<RunResult> refresh(Project project, {Operation? operation}) async {
    if (!project.legacy) return RunResult(2, '', sdkUnavailable);
    return runner.runProgram(
      [
        'bash',
        p.join(project.workspace, 'scripts/rv32-project'),
        '--project',
        project.folder,
        'drivers',
      ],
      cwd: project.workspace,
      mounts: [project.folder],
      environment: {
        'UV_PROJECT_ENVIRONMENT': '/tmp/platformapp-sdk-venv',
        'UV_CACHE_DIR': '/tmp/platformapp-uv-cache',
      },
      timeout: _timeout,
      cancel: operation?.cancel,
      onLog: operation?.onLog,
    );
  }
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
