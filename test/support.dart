/// Respostas reais do Tools (`tool/generate_fixtures.sh`) e um executor falso.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:platform_app/src/project.dart';
import 'package:platform_app/src/tools/api.dart';
import 'package:platform_app/src/tools/runner.dart';

String fixtureText(String name) =>
    File('test/fixtures/api/$name').readAsStringSync();

Map<String, dynamic> fixtureJson(String name) =>
    jsonDecode(fixtureText('$name.json')) as Map<String, dynamic>;

Map<String, dynamic> fixtureData(String name) =>
    fixtureJson(name)['data'] as Map<String, dynamic>;

/// O resultado que o comando daria: código 0 com `ok`, 1 sem.
RunResult fixtureResult(String name) => RunResult(
  fixtureJson(name)['ok'] == true ? 0 : 1,
  fixtureText('$name.json'),
  '',
);

class Call {
  Call(
    this.command,
    this.cwd,
    this.mounts,
    this.input,
    this.environment, [
    this.readOnlyMounts = const [],
    this.hostNetwork = false,
  ]);

  final List<String> readOnlyMounts;
  final bool hostNetwork;

  final List<String> command;
  final String? cwd;
  final List<String> mounts;
  final String? input;
  final Map<String, String> environment;

  Map<String, dynamic> get json => jsonDecode(input!) as Map<String, dynamic>;
}

/// Responde cada comando com o que [answer] devolver e guarda as chamadas.
class FakeRunner extends ToolsRunner {
  FakeRunner([this.answer]);

  FutureOr<RunResult> Function(
    Call call,
    void Function(String)? onLog,
    CancelToken? cancel,
  )?
  answer;
  final List<Call> calls = [];

  @override
  Future<RunResult> runProgram(
    List<String> command, {
    String? cwd,
    List<String> mounts = const [],
    List<String> readOnlyMounts = const [],
    Map<String, String> environment = const {},
    String? input,
    int cpus = 2,
    bool hostNetwork = false,
    Duration timeout = ToolsRunner.defaultTimeout,
    CancelToken? cancel,
    void Function(String line)? onLog,
  }) async {
    final call = Call(
      command,
      cwd,
      mounts,
      input,
      environment,
      readOnlyMounts,
      hostNetwork,
    );
    calls.add(call);
    return await answer?.call(call, onLog, cancel) ?? RunResult(0, '', '');
  }
}

/// Responde como o Tools durante a criação: o `new-project` escreve o
/// projeto na pasta do `--dir`, e o resto vem das fixtures.
RunResult draftAnswer(Call call) {
  final command = call.command;
  if (!command.contains('new-project')) {
    return fixtureResult(fixtureFor(command));
  }
  final dir = command[command.indexOf('--dir') + 1];
  final project = Directory(p.join(dir, 'meu-projeto'))..createSync();
  makeProject(project);
  final doc = fixtureJson('new_project');
  (doc['data'] as Map)['project'] = project.path;
  return RunResult(0, jsonEncode(doc), '');
}

/// O nome da fixture que responde a um comando do contrato.
String fixtureFor(List<String> command) {
  if (command.contains('build-libs')) return 'libs_image';
  if (command.contains('describe')) return 'describe';
  if (command.contains('base')) return 'base_status';
  if (command.contains('new-project')) return 'new_project';
  if (command.contains('show')) return 'show';
  if (command.contains('check')) return 'check';
  if (command.contains('--dry-run')) return 'apply_dry';
  return 'apply';
}

ToolsApi fakeApi(FakeRunner runner, Directory root) =>
    ToolsApi(runner, baseFolder: p.join(root.path, 'cache', 'base'));

/// Um projeto em disco no formato atual ou no antigo.
Project makeProject(
  Directory root, {
  bool legacy = false,
  bool software = false,
  bool sdk = false,
}) {
  final repo = legacy ? 'Insper-RISC-V' : 'hardware';
  const platform = 'src/cyclone-v/meu-projeto';
  Directory(p.join(root.path, repo, legacy ? 'boards' : 'Platform'))
      .createSync(recursive: true);
  Directory(p.join(root.path, repo, platform)).createSync(recursive: true);
  File(p.join(root.path, repo, platform, 'platform.yaml'))
      .writeAsStringSync('platform: meu-projeto\n');
  File(p.join(root.path, 'project.yaml')).writeAsStringSync(
    'name: Meu Projeto\nslug: meu-projeto\nboard: de0-cv\nrepo: $repo\nplatform: $platform\n',
  );
  if (sdk) {
    final scripts = Directory(
      legacy
          ? p.join(root.path, repo, 'scripts')
          : p.join(root.path, repo, 'Platform', 'sdk', 'scripts'),
    )..createSync(recursive: true);
    for (final name in ['rv32-new', 'rv32-project']) {
      File(p.join(scripts.path, name)).writeAsStringSync('');
    }
  }
  if (software) {
    File(p.join(root.path, 'rv32.toml'))
        .writeAsStringSync('[project]\nlanguage="rust"\n');
  }
  return Project.open(root.path);
}

Directory tempDir(void Function(void Function()) addTearDown) {
  final dir = Directory.systemTemp.createTempSync('platformapp-test-');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return dir;
}

/// O `data` do `platform show` como um Tools sem `resolved.memories`,
/// `resolved.holes` e `resolved.data_roles` o responderia.
void withoutResolvedMemories(Map<String, dynamic> data) {
  (data['resolved'] as Map<String, dynamic>)
    ..remove('memories')
    ..remove('holes')
    ..remove('data_roles');
}
