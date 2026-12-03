/// Compilação da FPGA com o Quartus do computador, montado somente para
/// leitura no contêiner, como faz o `./rt` do projeto.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'project.dart';
import 'tools/runner.dart';

const quartusDefaultRoot = '/opt/altera_lite';
const quartusDefaultVersion = '25.1std';
const _buildTimeout = Duration(hours: 1);

/// Uma instalação do Quartus no computador.
class Quartus {
  const Quartus(this.root, this.version);

  /// Pasta que guarda as versões.
  final String root;
  final String version;

  String get bin => p.join(root, version, 'quartus', 'bin');

  /// A instalação apontada por `QUARTUS_ROOT` e `QUARTUS_VERSION`, ou a do
  /// lugar padrão; null sem o `quartus_sh` ou com um caminho relativo.
  static Quartus? find(Map<String, String> environment) {
    final quartus = Quartus(
      environment['QUARTUS_ROOT'] ?? quartusDefaultRoot,
      environment['QUARTUS_VERSION'] ?? quartusDefaultVersion,
    );
    if (!p.isAbsolute(quartus.root)) return null;
    return File(p.join(quartus.bin, 'quartus_sh')).existsSync()
        ? quartus
        : null;
  }
}

/// Roda o `riscv-tools project build` do [project] com o [quartus].
Future<RunResult> buildFpga(
  ToolsRunner runner,
  Quartus quartus,
  Project project, {
  CancelToken? cancel,
  void Function(String line)? onLog,
}) => runner.runProgram(
  [
    // O `sh` só põe o Quartus no PATH da imagem; os argumentos seguem
    // separados. A saída vai para o erro para aparecer enquanto compila.
    'sh',
    '-c',
    r'export PATH="$QUARTUS_BIN:$PATH"; exec riscv-tools "$@" >&2',
    'riscv-tools',
    'project',
    'build',
    '--dir',
    project.folder,
  ],
  cwd: project.folder,
  mounts: [project.folder],
  readOnlyMounts: [quartus.root],
  environment: {
    'QUARTUS_ROOT': quartus.root,
    'QUARTUS_VERSION': quartus.version,
    'QUARTUS_BIN': quartus.bin,
  },
  cpus: 4,
  timeout: _buildTimeout,
  cancel: cancel,
  onLog: onLog,
);

/// O que os resumos do Quartus dizem da última compilação.
class FpgaSummary {
  const FpgaSummary({this.logic, required this.negativeSlacks});

  /// A linha de ocupação da lógica, como o Quartus a escreve.
  final String? logic;

  /// Quantas análises terminaram com folga negativa.
  final int negativeSlacks;

  String get text {
    final timing = negativeSlacks == 0
        ? 'O tempo fechou.'
        : 'O tempo NÃO fechou: $negativeSlacks análises com folga negativa. '
              'Não grave a placa com este resultado.';
    return [?logic, timing].join('\n');
  }

  /// Lê os resumos na pasta que o `config.yaml` indica; null se faltarem.
  static FpgaSummary? read(Project project) {
    try {
      final config = loadYaml(File(project.configFile).readAsStringSync());
      final folder = config['quartus']['project_dir'] as String;
      final output = Directory(
        p.join(project.workspace, folder, 'output_files'),
      );
      String? summary(String suffix) {
        for (final file in output.listSync().whereType<File>()) {
          if (file.path.endsWith(suffix)) return file.readAsStringSync();
        }
        return null;
      }

      final timing = summary('.sta.summary');
      if (timing == null) return null;
      final logic = RegExp(
        r'^(Logic utilization|Total logic elements).*$',
        multiLine: true,
      ).firstMatch(summary('.fit.summary') ?? '');
      return FpgaSummary(
        logic: logic?.group(0),
        negativeSlacks: RegExp(
          r'^Slack\s*:\s*-',
          multiLine: true,
        ).allMatches(timing).length,
      );
    } on Object {
      // Arquivo ausente ou fora do formato: sem resumo, o registro basta.
      return null;
    }
  }
}
