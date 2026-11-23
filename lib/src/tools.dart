/// Configurações do app, catálogo do repositório Insper-RISC-V e execução
/// do `riscv-tools`. A validação e a geração são sempre do Tools: o app
/// não repete nenhuma regra do mapa.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yaml/yaml.dart';

final RegExp _name = RegExp(r'^[a-z][a-z0-9]*(?:-[a-z0-9]+)*$');

/// Nome de plataforma aceito pelo Tools (minúsculas, dígitos e hífens).
bool validName(String value) => _name.hasMatch(value);

/// As letras acentuadas e os sinais que a decomposição Unicode (NFKD) do
/// Tools reduz a uma letra de a a z: `Ação` vira `acao`, `Nº` vira `no`.
const _accents = {
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ã': 'a',
  'ä': 'a',
  'å': 'a',
  'ā': 'a',
  'ă': 'a',
  'ą': 'a',
  'ª': 'a',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'ē': 'e',
  'ĕ': 'e',
  'ė': 'e',
  'ę': 'e',
  'ě': 'e',
  'í': 'i',
  'ì': 'i',
  'î': 'i',
  'ï': 'i',
  'ĩ': 'i',
  'ī': 'i',
  'ĭ': 'i',
  'į': 'i',
  'ó': 'o',
  'ò': 'o',
  'ô': 'o',
  'õ': 'o',
  'ö': 'o',
  'ō': 'o',
  'ŏ': 'o',
  'ő': 'o',
  'º': 'o',
  'ú': 'u',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ũ': 'u',
  'ū': 'u',
  'ŭ': 'u',
  'ů': 'u',
  'ű': 'u',
  'ų': 'u',
  'ç': 'c',
  'ć': 'c',
  'č': 'c',
  'ñ': 'n',
  'ń': 'n',
  'ň': 'n',
  'ý': 'y',
  'ÿ': 'y',
  'š': 's',
  'ś': 's',
  'ž': 'z',
  'ź': 'z',
  'ż': 'z',
  'ď': 'd',
  'ř': 'r',
  'ť': 't',
  'ł': 'l',
};

/// Os caracteres que o `new-project` aceita num nome: letras (de qualquer
/// caixa, com acento), dígitos, espaço, hífen e sublinhado. Barra, ponto,
/// aspas, `$`, `;` e `:` são recusados.
final RegExp _titleChars = RegExp(r'^[\p{L}0-9 _-]+$', unicode: true);

/// O identificador do projeto, calculado como o `new-project` o calcula: em
/// minúsculas, sem acento, com espaços, sublinhados e hífens repetidos
/// virando um hífen, sem hífen nas pontas. Vira o nome da pasta, da
/// plataforma, dos arquivos e do projeto Quartus. Devolve vazio se o nome
/// tem um caractere recusado ou o identificador não começa por letra e usa
/// só a a z, dígitos e hífens.
String slugify(String input) {
  final title = input.trim();
  if (title.isEmpty || !_titleChars.hasMatch(title)) return '';
  final plain = title
      .toLowerCase()
      .split('')
      .map((c) => _accents[c] ?? c)
      .join();
  final slug = plain
      .replaceAll(RegExp(r'[\s_-]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return _name.hasMatch(slug) ? slug : '';
}

/// Configurações guardadas no computador.
class Settings {
  Settings({required this.projects});

  /// Pasta onde os projetos novos são criados.
  String projects;

  static String get defaultProjects =>
      p.join(Platform.environment['HOME'] ?? '', 'Insper-Projects');

  static Future<Settings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return Settings(projects: prefs.getString('projects') ?? defaultProjects);
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('projects', projects);
  }
}

final RegExp _range = RegExp(r'\[(\d+):(\d+)\]');

/// Quantos itens uma expressão de sinais do `board.yaml` nomeia:
/// `LEDR[9:0]` são 10, e `HEX[5:0][6:0]` são 6 (o primeiro intervalo é o
/// índice, o segundo são os bits de cada um). Sem intervalo, 1.
int signalCount(String signals) {
  final ranges = _range.allMatches(signals).toList();
  if (ranges.isEmpty) return 1;
  final first = ranges.first;
  return (int.parse(first.group(1)!) - int.parse(first.group(2)!)).abs() + 1;
}

const _ioLabels = {
  'leds': ('LED', 'LEDs'),
  'switches': ('chave', 'chaves'),
  'keys': ('botão', 'botões'),
  'display': ('display de 7 segmentos', 'displays de 7 segmentos'),
};

/// Resumo da E/S de uma placa com as quantidades, como
/// "10 LEDs, 10 chaves, 4 botões, 6 displays de 7 segmentos".
String describeIo(Map<String, String> io) {
  final parts = <String>[];
  for (final e in io.entries) {
    final n = signalCount(e.value);
    final label = _ioLabels[e.key];
    parts.add(
      label == null ? '${e.key}: $n' : '$n ${n == 1 ? label.$1 : label.$2}',
    );
  }
  return parts.isEmpty
      ? 'sem LEDs, chaves, botões nem displays'
      : parts.join(', ');
}

/// Placas e perfis que o repositório oferece.
class Catalog {
  Catalog(this.boards, this.profiles);

  final List<String> boards;
  final List<String> profiles;

  /// Lê `boards/*/board.yaml` e `Core/profiles/*.yaml` de [repo].
  static Catalog read(String repo) {
    final boards = <String>[];
    final boardsDir = Directory(p.join(repo, 'boards'));
    if (boardsDir.existsSync()) {
      for (final d in boardsDir.listSync().whereType<Directory>()) {
        if (File(p.join(d.path, 'board.yaml')).existsSync()) {
          boards.add(p.basename(d.path));
        }
      }
    }
    final profiles = <String>[];
    final profDir = Directory(p.join(repo, 'Core', 'profiles'));
    if (profDir.existsSync()) {
      for (final f in profDir.listSync().whereType<File>()) {
        final n = p.basenameWithoutExtension(f.path);
        if (f.path.endsWith('.yaml') && n != 'matrix') profiles.add(n);
      }
    }
    boards.sort();
    profiles.sort();
    return Catalog(boards, profiles);
  }
}

/// Dados de uma placa que o editor mostra, só para leitura.
class BoardInfo {
  BoardInfo(
    this.name,
    this.device,
    this.family,
    this.io,
    this.notes,
    this.pins, {
    this.uart = const {},
    this.video = const {},
    this.memories = const {},
    this.directions = const {},
    this.reserved = const {},
    this.buses = const {},
    this.memoryInfo = const {},
  });

  /// Os papéis de pinos dos periféricos externos (`buses` do `board.yaml`): para
  /// cada papel, uma lista com os sinais de cada cópia (`clk`: `PS2_CLK`…).
  final Map<String, List<Map<String, String>>> buses;

  /// O chip e a quantidade de cada memória externa (`memories` do `board.yaml`).
  final Map<String, ({String chip, int chips, int? bytes})> memoryInfo;

  /// Sinais que o `pins.yaml` lista em `conflicts` (alias de um chip externo
  /// reservado, por exemplo `GPIO_0[2]` na DE0-CV): não devem receber periférico.
  final Set<String> reserved;

  /// Direção de cada sinal do `pins.yaml` (`inout`, `in`, `out`), por nome.
  final Map<String, String> directions;

  /// Os tipos de memória que a placa tem (`memories` do `board.yaml`):
  /// `sdram`, `sram`, `nor`, `serial_flash`, `onchip_flash`.
  final Set<String> memories;

  /// O papel `io.video` da placa (VGA ou HDMI): `kind`, `channel_bits`,
  /// `signals` (prefixo dos pinos) e `default_mode`. Vazio se não tem.
  final Map<String, String> video;

  /// Os pinos da UART da placa (`console.uart`): `rx` e `tx`, com o nome do
  /// sinal. Vazio se a placa não tem UART em pinos.
  final Map<String, String> uart;

  final String name;
  final String device;
  final String family;
  final Map<String, String> io;
  final List<String> notes;

  /// Sinais do `pins.yaml`: nome, pino e selo de certeza.
  final List<({String name, String pin, String confirmed})> pins;

  static BoardInfo? read(String repo, String board) {
    final file = File(p.join(repo, 'boards', board, 'board.yaml'));
    if (!file.existsSync()) return null;
    final doc = loadYaml(file.readAsStringSync());
    if (doc is! YamlMap) return null;
    final io = <String, String>{};
    final video = <String, String>{};
    final ioNode = doc['io'];
    if (ioNode is YamlMap) {
      for (final e in ioNode.entries) {
        final v = e.value;
        if (e.key == 'video' && v is YamlMap) {
          for (final f in v.entries) {
            if (f.value is! YamlList && f.value is! YamlMap) {
              video['${f.key}'] = '${f.value}';
            }
          }
          continue;
        }
        io['${e.key}'] = v is YamlMap ? '${v['signals']}' : '$v';
      }
    }
    final pins = <({String name, String pin, String confirmed})>[];
    final directions = <String, String>{};
    final reserved = <String>{};
    final pinsFile = File(p.join(repo, 'boards', board, 'pins.yaml'));
    if (pinsFile.existsSync()) {
      final pd = loadYaml(pinsFile.readAsStringSync());
      if (pd is YamlMap && pd['conflicts'] is YamlList) {
        for (final c in pd['conflicts'] as YamlList) {
          if (c is YamlMap && c['signals'] is YamlList) {
            for (final s in c['signals'] as YamlList) {
              reserved.add('$s');
            }
          }
        }
      }
      if (pd is YamlMap && pd['signals'] is YamlList) {
        for (final s in pd['signals'] as YamlList) {
          pins.add((
            name: '${s['name']}',
            pin: '${s['pin']}',
            confirmed: '${s['confirmed']}',
          ));
          if (s['direction'] != null) {
            directions['${s['name']}'] = '${s['direction']}';
          }
        }
      }
    }
    return BoardInfo(
      '${doc['name'] ?? board}',
      '${doc['device'] ?? ''}',
      '${doc['family'] ?? ''}',
      io,
      [for (final n in (doc['notes'] as YamlList? ?? YamlList())) '$n'],
      pins,
      directions: directions,
      reserved: reserved,
      video: video,
      buses: _readBuses(doc['buses']),
      memoryInfo: _readMemoryInfo(doc['memories']),
      memories: doc['memories'] is YamlMap
          ? {for (final k in (doc['memories'] as YamlMap).keys) '$k'}
          : const {},
      uart: {
        if (doc['console'] is YamlMap &&
            (doc['console'] as YamlMap)['uart'] is YamlMap)
          for (final e
              in ((doc['console'] as YamlMap)['uart'] as YamlMap).entries)
            '${e.key}': '${e.value}',
      },
    );
  }
}

/// Resultado de uma execução do Tools.
class RunResult {
  RunResult(this.code, this.out, this.err);
  final int code;
  final String out;
  final String err;
  bool get ok => code == 0;
}

/// Imagem do Docker que traz o `riscv-tools`.
const toolsImage = 'ghcr.io/insper-riscv/dev_tools:latest';

/// Executa o `riscv-tools` sempre no container [toolsImage], sem passar
/// por shell, com as pastas de [mounts] montadas no mesmo caminho de
/// fora, para que os caminhos dos argumentos valham dentro.
class ToolsRunner {
  const ToolsRunner();

  Future<RunResult> run(
    List<String> args, {
    String? cwd,
    List<String> mounts = const [],
  }) => runProgram(['riscv-tools', ...args], cwd: cwd, mounts: mounts);

  /// Shared bounded Docker execution; arguments never pass through a shell.
  Future<RunResult> runProgram(
    List<String> command, {
    String? cwd,
    List<String> mounts = const [],
    Map<String, String> environment = const {},
  }) async {
    final bad = [
      ...mounts,
      ?cwd,
    ].where((m) => m.contains(':') || m.contains('\n'));
    if (bad.isNotEmpty) {
      return RunResult(
        2,
        '',
        'Caminho recusado para o docker: "${bad.first}".',
      );
    }
    try {
      final ids = await Future.wait([
        Process.run('id', ['-u']),
        Process.run('id', ['-g']),
      ]);
      final argv = [
        'run',
        '--rm',
        '--memory=8g',
        '--memory-swap=8g',
        '--cpus=2',
        '--user',
        '${ids[0].stdout}:${ids[1].stdout}'.replaceAll('\n', ''),
        '-e',
        'HOME=/tmp',
        for (final entry in environment.entries) ...[
          '-e',
          '${entry.key}=${entry.value}',
        ],
        for (final m in mounts.toSet()) ...['-v', '$m:$m'],
        if (cwd != null) ...['-w', cwd],
        toolsImage,
        ...command,
      ];
      final process = await Process.start('docker', argv);
      final output = process.stdout.transform(utf8.decoder).join();
      final errors = process.stderr.transform(utf8.decoder).join();
      try {
        final code = await process.exitCode.timeout(
          const Duration(minutes: 10),
        );
        return RunResult(code, await output, await errors);
      } on TimeoutException {
        process.kill(ProcessSignal.sigterm);
        try {
          await process.exitCode.timeout(const Duration(seconds: 5));
        } on TimeoutException {
          process.kill(ProcessSignal.sigkill);
        }
        return RunResult(
          124,
          await output,
          'A operação excedeu dez minutos.\n${await errors}',
        );
      }
    } on ProcessException catch (e) {
      return RunResult(127, '', 'Falha ao executar o docker: ${e.message}');
    }
  }

  /// The bundled SDK is copied only into this project's hardware checkout.
  Future<RunResult> createSoftware(
    Project project,
    String language,
    Uint8List bundle,
  ) async {
    if (!const {'c', 'rust'}.contains(language)) {
      return RunResult(2, '', 'Escolha C ou Rust.');
    }
    return _runBundledSdk(project, bundle, [
      'create',
      '--project-root',
      project.folder,
      '--hardware-root',
      project.repo,
      '--platform',
      p.relative(project.platformFile, from: project.repo),
      '--language',
      language,
    ]);
  }

  Future<RunResult> createHardware(
    String folder,
    String repo,
    List<String> arguments,
    Uint8List bundle,
  ) => _runBundledSdk(Project(folder, '', '', repo, ''), bundle, [
    'hardware',
    '--project-root',
    folder,
    '--hardware-root',
    repo,
    '--',
    ...arguments,
  ]);

  Future<RunResult> _runBundledSdk(
    Project project,
    Uint8List bundle,
    List<String> arguments,
  ) async {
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
      return await runProgram(
        ['python3', '-c', bootstrap, archive.path, destination, ...arguments],
        cwd: project.repo,
        mounts: [project.folder, temporary.path],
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

  Future<RunResult> refreshSoftware(Project project) => runProgram(
    [
      'bash',
      p.join(project.repo, 'scripts/rv32-project'),
      '--project',
      project.folder,
      'drivers',
    ],
    cwd: project.repo,
    mounts: [project.folder],
    environment: {
      'UV_PROJECT_ENVIRONMENT': '/tmp/platformapp-sdk-venv',
      'UV_CACHE_DIR': '/tmp/platformapp-uv-cache',
    },
  );
}

/// Um projeto aberto: a pasta, o checkout e o `platform.yaml`.
class Project {
  Project(this.folder, this.name, this.board, this.repo, this.platformFile);

  final String folder;
  final String name;
  final String board;
  final String repo;
  final String platformFile;

  /// Abre a pasta de um projeto criado pelo `new-project` (tem `project.yaml`).
  static Project open(String folder) {
    var manifest = File(p.join(folder, 'project.yaml'));
    if (!manifest.existsSync()) {
      // Pasta que contém projetos: se uma subpasta só é um projeto, abre ela.
      final inner = Directory(folder).existsSync()
          ? [
              for (final e in Directory(folder).listSync())
                if (e is Directory &&
                    File(p.join(e.path, 'project.yaml')).existsSync())
                  e.path,
            ]
          : <String>[];
      if (inner.length == 1) return open(inner.single);
      throw FormatException(
        inner.isEmpty
            ? 'Esta pasta não é um projeto: falta o project.yaml. Escolha a pasta do projeto, a que contém o Insper-RISC-V.'
            : 'Há mais de um projeto nesta pasta. Escolha a pasta de um deles.',
      );
    }
    final doc = loadYaml(manifest.readAsStringSync());
    if (doc is! YamlMap) throw const FormatException('project.yaml inválido');
    final repo = p.normalize(p.join(folder, '${doc['repo']}'));
    final platform = p.normalize(
      p.join(repo, '${doc['platform']}', 'platform.yaml'),
    );
    // O manifesto não pode apontar para fora da pasta do projeto.
    if (!p.isWithin(folder, repo) || !p.isWithin(folder, platform)) {
      throw const FormatException('project.yaml aponta para fora da pasta');
    }
    return Project(folder, '${doc['name']}', '${doc['board']}', repo, platform);
  }
}

/// Lê a seção `buses`: um mapa de pinos ou uma lista deles para cada papel.
Map<String, List<Map<String, String>>> _readBuses(Object? node) {
  if (node is! YamlMap) return const {};
  Map<String, String> one(Object? m) => m is YamlMap
      ? {for (final e in m.entries) '${e.key}': '${e.value}'}
      : const {};
  return {
    for (final e in node.entries)
      '${e.key}': e.value is YamlList
          ? [for (final m in e.value as YamlList) one(m)]
          : [one(e.value)],
  };
}

/// Chip e quantidade das memórias que o `board.yaml` descreve com `chip`.
Map<String, ({String chip, int chips, int? bytes})> _readMemoryInfo(
  Object? node,
) {
  if (node is! YamlMap) return const {};
  return {
    for (final e in node.entries)
      if (e.value is YamlMap &&
          ((e.value as YamlMap)['chip'] != null ||
              _bytesOf(e.value as YamlMap) != null))
        '${e.key}': (
          bytes: _bytesOf(e.value as YamlMap),
          chip: '${(e.value as YamlMap)['chip'] ?? ''}',
          chips: (e.value as YamlMap)['chips'] is int
              ? (e.value as YamlMap)['chips'] as int
              : 1,
        ),
  };
}

/// O tamanho que o `board.yaml` escreve para uma memória (`bytes` ou
/// `user_bytes`), ou null.
int? _bytesOf(YamlMap m) {
  final v = m['bytes'] ?? m['user_bytes'];
  return v is int ? v : null;
}
