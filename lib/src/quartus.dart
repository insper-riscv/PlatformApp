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

/// Os programas já compilados para a placa (`build/real/*.mif`), por nome.
Map<String, String> boardPrograms(Project project) {
  final folder = Directory(p.join(project.workspace, 'build', 'real'));
  if (!folder.existsSync()) return const {};
  final files = [
    for (final file in folder.listSync().whereType<File>())
      if (p.extension(file.path) == '.mif') file.path,
  ]..sort();
  return {for (final path in files) p.basenameWithoutExtension(path): path};
}

/// Nome do computador na trava da placa, como o `hostname -s` do `./rt`.
String shortHostName() => Platform.localHostname.split('.').first;

/// O ambiente de um comando que fala com a placa: o Quartus, o nome do
/// computador na trava e a rede, por onde se alcança o servidor JTAG. O
/// `/tmp` montado é onde fica o arquivo da trava, o mesmo de quem usa a placa
/// por fora do app.
Future<RunResult> _onBoard(
  ToolsRunner runner,
  Quartus quartus,
  Project project,
  List<String> command, {
  required CancelToken? cancel,
  required void Function(String line)? onLog,
}) async {
  // O jtagconfig do computador inicia o jtagd que o contêiner alcança. Sem
  // ele o próprio comando diz que não achou o cabo.
  final jtagconfig = p.join(quartus.bin, 'jtagconfig');
  if (File(jtagconfig).existsSync()) {
    try {
      await Process.run(jtagconfig, const []);
    } on ProcessException {
      // Idem.
    }
  }
  return runner.runProgram(
    [
      'sh',
      '-c',
      r'export PATH="$QUARTUS_BIN:$PATH"; exec riscv-tools "$@" >&2',
      'riscv-tools',
      ...command,
    ],
    cwd: project.folder,
    mounts: [project.folder, '/tmp'],
    readOnlyMounts: [quartus.root],
    environment: {
      'QUARTUS_ROOT': quartus.root,
      'QUARTUS_VERSION': quartus.version,
      'QUARTUS_BIN': quartus.bin,
      'RISCV_TOOLS_HOST': shortHostName(),
    },
    cpus: 4,
    hostNetwork: true,
    timeout: _buildTimeout,
    cancel: cancel,
    onLog: onLog,
  );
}

/// Compila a FPGA com o programa [mif] embutido e grava a placa
/// (`project flash`), esperando a vez na trava da placa.
Future<RunResult> flashBoard(
  ToolsRunner runner,
  Quartus quartus,
  Project project,
  String mif, {
  CancelToken? cancel,
  void Function(String line)? onLog,
}) => _onBoard(
  runner,
  quartus,
  project,
  ['project', 'flash', mif, '--dir', project.folder],
  cancel: cancel,
  onLog: onLog,
);

/// Carrega o programa [name] pela JTAG na placa já gravada e confere o
/// resultado dele, sem compilar a FPGA.
Future<RunResult> runOnBoard(
  ToolsRunner runner,
  Quartus quartus,
  Project project,
  String name, {
  CancelToken? cancel,
  void Function(String line)? onLog,
}) => _onBoard(
  runner,
  quartus,
  project,
  [
    '--root',
    project.workspace,
    '--config',
    project.configFile,
    'run',
    '--skip-reconfigure',
    '--skip-recompile',
    '--only',
    name,
  ],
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
