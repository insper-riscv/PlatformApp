/// O que os testes de ponta a ponta dividem.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:platform_app/src/tools/api.dart';
import 'package:platform_app/src/tools/envelope.dart';
import 'package:platform_app/src/tools/runner.dart';

/// Só um contêiner pesado por vez nesta máquina: o `run` espera os outros.
Future<Process> oneAtATime(String executable, List<String> args) async {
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

/// A API sobre uma base própria em [root]. Com `PAPP_E2E_VENV`, usa o Tools
/// desse ambiente (montado no contêiner, com o código em `PAPP_E2E_TOOLS`) em
/// vez do que a imagem traz.
ToolsApi e2eApi(Directory root) {
  final env = Platform.environment;
  final venv = env['PAPP_E2E_VENV'];
  return ToolsApi(
    ToolsRunner(
      start: oneAtATime,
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
}

String problemText(Problem problem) =>
    '${problem.severity} ${problem.code}: ${problem.message}';
