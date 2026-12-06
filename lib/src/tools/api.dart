/// Os comandos JSON do contrato entre o app e o Tools.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../project.dart';
import 'changes.dart';
import 'envelope.dart';
import 'models.dart';
import 'runner.dart';

/// O andamento e o cancelamento de uma operação.
class Operation {
  Operation({CancelToken? cancel, this.onLog})
    : cancel = cancel ?? CancelToken();

  final CancelToken cancel;
  final void Function(String line)? onLog;
}

/// Tempo limite de cada operação; as que usam a rede podem levar minutos.
class Timeouts {
  static const baseStatus = Duration(minutes: 2);
  static const baseDownload = Duration(minutes: 20);
  static const describe = Duration(minutes: 2);
  static const newProject = Duration(minutes: 20);
  static const show = Duration(minutes: 2);
  static const check = Duration(minutes: 5);
  static const apply = Duration(minutes: 5);
  static const generate = Duration(minutes: 15);
  static const asicCheck = Duration(minutes: 30);
}

/// Resposta de uma operação já tipada.
class Answer<T> {
  Answer(this.value, this.problems);

  final T value;
  final List<Problem> problems;
}

class ToolsApi {
  ToolsApi(this.runner, {required this.baseFolder, this.source = ''});

  final ToolsRunner runner;

  /// A cópia local da base (`--base`), sempre passada ao Tools.
  String baseFolder;

  /// Origem da base; vazio usa a do Tools (a `Platform` do GitHub).
  String source;

  /// `riscv-tools/base` na pasta de cache do usuário, como o Tools.
  static String defaultBaseFolder([Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    final cache = env['XDG_CACHE_HOME'];
    return p.join(
      cache != null && cache.isNotEmpty
          ? cache
          : p.join(env['HOME'] ?? '', '.cache'),
      'riscv-tools',
      'base',
    );
  }

  Future<Reply> _call(
    List<String> args, {
    required Duration timeout,
    List<String> mounts = const [],
    String? cwd,
    String? input,
    List<String> readOnlyMounts = const [],
    Operation? operation,
  }) async => parseReply(
    await runner.run(
      args,
      cwd: cwd,
      mounts: mounts,
      readOnlyMounts: readOnlyMounts,
      input: input,
      timeout: timeout,
      cancel: operation?.cancel,
      onLog: operation?.onLog,
    ),
  );

  /// A pasta que contém a base (o `fetch` cria e renomeia ali) e, com uma
  /// origem em pasta local, a própria origem.
  Future<List<String>> _baseMounts({String? origin}) async {
    final parent = p.dirname(baseFolder);
    Directory(parent).createSync(recursive: true);
    return [
      parent,
      for (final s in {source, ?origin})
        if (s.isNotEmpty && p.isAbsolute(s) && Directory(s).existsSync()) s,
    ];
  }

  /// A origem que a cópia da base registra, quando é uma pasta local.
  String? _originOfBase() {
    final config = File(p.join(baseFolder, '.gitmodules'));
    if (!config.existsSync()) return null;
    final match = RegExp(r'path = Platform\s*\n\s*url = (.+)')
        .firstMatch(config.readAsStringSync());
    return match?.group(1)?.trim();
  }

  Future<BaseStatus> baseStatus({
    bool remote = true,
    Operation? operation,
  }) async {
    final reply = await _call(
      ['base', 'status', '--base', baseFolder, if (!remote) '--no-remote'],
      mounts: await _baseMounts(origin: _originOfBase()),
      timeout: Timeouts.baseStatus,
      operation: operation,
    );
    return BaseStatus(reply.data);
  }

  Future<BaseStatus> baseFetch({Operation? operation}) async {
    final reply = await _call(
      [
        'base',
        'fetch',
        '--base',
        baseFolder,
        if (source.isNotEmpty) ...['--source', source],
      ],
      mounts: await _baseMounts(),
      timeout: Timeouts.baseDownload,
      operation: operation,
    );
    return BaseStatus(reply.data);
  }

  Future<BaseStatus> baseUpdate({Operation? operation}) async {
    final reply = await _call(
      ['base', 'update', '--base', baseFolder],
      mounts: await _baseMounts(origin: _originOfBase()),
      timeout: Timeouts.baseDownload,
      operation: operation,
    );
    return BaseStatus(reply.data);
  }

  /// Descreve a base, ou a do projeto aberto quando ele monta a `Platform`.
  Future<Answer<BaseDescription>> describe({
    Project? project,
    String? board,
    Operation? operation,
  }) async {
    final own = project != null && project.layout == ProjectLayout.platform;
    final reply = await _call(
      [
        if (own) ...['--root', project.workspace],
        'describe',
        if (!own) ...['--base', baseFolder],
        if (board != null && board.isNotEmpty) ...['--board', board],
      ],
      mounts: own ? [project.folder] : await _baseMounts(),
      timeout: Timeouts.describe,
      operation: operation,
    );
    return Answer(BaseDescription(reply.data), reply.problems);
  }

  /// Cria um projeto em [directory] a partir da cópia da base.
  Future<Answer<NewProjectResult>> newProject(
    Map<String, dynamic> spec,
    String directory, {
    Operation? operation,
  }) async {
    final reply = await _call(
      ['new-project', '--spec', '-', '--dir', directory, '--base', baseFolder],
      input: jsonEncode({'schema_version': schemaVersion, ...spec}),
      mounts: [directory, ...await _baseMounts()],
      timeout: Timeouts.newProject,
      operation: operation,
    );
    return Answer(NewProjectResult(reply.data), reply.problems);
  }

  /// Cria em [to] o projeto de [project] para a placa [board], sem escrever
  /// o original, que vai montado só para leitura. Com [dryRun], só relata.
  Future<Answer<MigrationResult>> migrate(
    Project project, {
    required String board,
    required String to,
    bool dryRun = false,
    Operation? operation,
  }) async {
    final reply = await _call(
      [
        'project',
        'migrate',
        '--dir',
        project.folder,
        '--board',
        board,
        '--to',
        to,
        '--base',
        baseFolder,
        if (dryRun) '--dry-run',
      ],
      mounts: [p.dirname(to), ...await _baseMounts()],
      readOnlyMounts: [project.folder],
      timeout: Timeouts.newProject,
      operation: operation,
    );
    return Answer(MigrationResult(reply.data), reply.problems);
  }

  Future<Reply> _platform(
    Project project,
    String action, {
    required Duration timeout,
    List<String> arguments = const [],
    String? input,
    Operation? operation,
  }) => _call(
    [
      '--root',
      project.workspace,
      'platform',
      action,
      '--platform',
      project.platformRelative,
      ...arguments,
    ],
    cwd: project.workspace,
    mounts: [project.folder],
    input: input,
    timeout: timeout,
    operation: operation,
  );

  Future<Answer<PlatformView>> show(
    Project project, {
    Operation? operation,
  }) async {
    final reply = await _platform(
      project,
      'show',
      timeout: Timeouts.show,
      operation: operation,
    );
    return Answer(PlatformView(reply.data, reply.toolsVersion), reply.problems);
  }

  /// `platform check`; o valor diz se passou.
  Future<Answer<bool>> check(Project project, {Operation? operation}) async {
    final reply = await _platform(
      project,
      'check',
      timeout: Timeouts.check,
      operation: operation,
    );
    return Answer(reply.data['passed'] == true, reply.problems);
  }

  Future<Answer<ApplyResult>> apply(
    Project project,
    List<Change> changes, {
    required String revision,
    bool derive = true,
    bool dryRun = false,
    bool generate = false,
    List<String> resolve = const [],
    Operation? operation,
  }) async {
    final reply = await _platform(
      project,
      'apply',
      arguments: [
        '--changes',
        '-',
        if (dryRun) '--dry-run',
        if (generate) '--generate',
      ],
      input: jsonEncode({
        'schema_version': schemaVersion,
        'revision': revision,
        'derive': derive,
        'changes': [for (final c in changes) c.toJson()],
        if (resolve.isNotEmpty) 'resolve': resolve,
      }),
      timeout: generate ? Timeouts.generate : Timeouts.apply,
      operation: operation,
    );
    return Answer(ApplyResult(reply.data), reply.problems);
  }

  Future<Reply> _asic(
    Project project,
    String action, {
    required Duration timeout,
    Operation? operation,
  }) async {
    try {
      return await _call(
        [
          '--root',
          project.workspace,
          'asic',
          action,
          '--platform',
          project.platformRelative,
        ],
        cwd: project.workspace,
        mounts: [project.folder],
        timeout: timeout,
        operation: operation,
      );
    } on ToolsError catch (e) {
      if (e.code != 'unsupported_tools') rethrow;
      throw ToolsError(
        e.code,
        'O riscv-tools da imagem dev_tools não tem o asic. É preciso o Tools '
        '$minimumAsicTools ou mais novo: atualize a imagem em Configurações.',
        log: e.log,
      );
    }
  }

  /// `asic generate`: escreve o topo e os arquivos de entrega.
  Future<Answer<AsicFiles>> asicGenerate(
    Project project, {
    Operation? operation,
  }) async {
    final reply = await _asic(
      project,
      'generate',
      timeout: Timeouts.generate,
      operation: operation,
    );
    return Answer(AsicFiles(reply.data), reply.problems);
  }

  /// `asic check`. Uma netlist reprovada é uma resposta, com o mesmo `data`
  /// e os achados; só lança quando não há relatório para mostrar.
  Future<Answer<AsicReport>> asicCheck(
    Project project, {
    Operation? operation,
  }) async {
    try {
      final reply = await _asic(
        project,
        'check',
        timeout: Timeouts.asicCheck,
        operation: operation,
      );
      return Answer(AsicReport(reply.data), reply.problems);
    } on ToolsError catch (e) {
      final data = e.data;
      if (e.code != 'check_failed' || data == null) rethrow;
      return Answer(AsicReport(data), e.problems);
    }
  }
}
