/// Execução de programas na imagem `dev_tools`, sem passar por shell: saída
/// ao vivo, cancelamento (o contêiner tem nome e é morto) e tempo limite.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A imagem publicada que traz o `riscv-tools`.
const officialToolsImage = 'ghcr.io/insper-riscv/dev_tools:latest';

/// A imagem usada: a publicada, ou a de `PLATFORMAPP_TOOLS_IMAGE`, para
/// testar um Tools que ainda não foi publicado.
final String toolsImage = () {
  final chosen = Platform.environment['PLATFORMAPP_TOOLS_IMAGE']?.trim();
  return chosen == null || chosen.isEmpty ? officialToolsImage : chosen;
}();

/// Como uma execução terminou.
enum RunOutcome { done, cancelled, timedOut }

/// Resultado de uma execução.
class RunResult {
  RunResult(this.code, this.out, this.err, {this.outcome = RunOutcome.done});

  final int code;
  final String out;
  final String err;
  final RunOutcome outcome;

  bool get ok => code == 0 && outcome == RunOutcome.done;
}

/// Pedido de cancelamento de uma operação em andamento.
class CancelToken {
  final _done = Completer<void>();

  bool get cancelled => _done.isCompleted;
  Future<void> get whenCancelled => _done.future;

  void cancel() {
    if (!_done.isCompleted) _done.complete();
  }
}

/// O que está em andamento, para encerrar antes de o app fechar: sem isso o
/// contêiner continua rodando e a pasta provisória de uma criação fica.
class RunningWork {
  final _items = <(CancelToken, Completer<void>)>{};
  bool _closing = false;
  final cleanups = <void Function()>{};

  /// Roda [work], que obedece a [cancel] e limpa o que for dele antes de
  /// terminar. Durante o encerramento o pedido já chega cancelado.
  Future<T> track<T>(CancelToken cancel, Future<T> Function() work) async {
    final item = (cancel, Completer<void>());
    _items.add(item);
    if (_closing) cancel.cancel();
    try {
      return await work();
    } finally {
      _items.remove(item);
      item.$2.complete();
    }
  }

  /// Cancela tudo e espera terminar, no máximo [limit].
  Future<void> shutdown({Duration limit = const Duration(seconds: 30)}) {
    _closing = true;
    Future<void> drain() async {
      while (_items.isNotEmpty) {
        for (final (cancel, _) in _items) {
          cancel.cancel();
        }
        await Future.wait([for (final (_, done) in _items) done.future]);
      }
      // O que fica parado esperando o usuário, como um rascunho de projeto.
      for (final cleanup in [...cleanups]) {
        cleanup();
      }
      cleanups.clear();
    }

    return drain().timeout(limit, onTimeout: () {});
  }
}

/// Inicia um processo; os testes trocam por um falso.
typedef ProcessStarter = Future<Process> Function(
  String executable,
  List<String> arguments,
);

/// Executa o `riscv-tools` sempre num contêiner [image], com as pastas de
/// [mounts] montadas no mesmo caminho de fora, para que os caminhos dos
/// argumentos valham dentro.
class ToolsRunner {
  ToolsRunner({
    ProcessStarter? start,
    String? image,
    this.memory = '8g',
    this.environment = const {},
    this.mounts = const [],
    this.killInterval = const Duration(milliseconds: 500),
  }) : image = image ?? toolsImage,
       _start = start ?? Process.start;

  final ProcessStarter _start;
  final String image;

  /// As execuções deste executor e o que as envolve.
  final RunningWork work = RunningWork();

  /// Limite de memória de cada contêiner.
  final String memory;

  /// Variáveis e pastas acrescentadas a toda execução.
  final Map<String, String> environment;
  final List<String> mounts;

  /// Intervalo entre as tentativas de matar o contêiner.
  final Duration killInterval;

  static int _sequence = 0;

  static const defaultTimeout = Duration(minutes: 5);
  static const _killAttempts = 10;

  Future<RunResult> run(
    List<String> args, {
    String? cwd,
    List<String> mounts = const [],
    List<String> readOnlyMounts = const [],
    String? input,
    Duration timeout = defaultTimeout,
    CancelToken? cancel,
    void Function(String line)? onLog,
  }) => runProgram(
    ['riscv-tools', ...args],
    cwd: cwd,
    mounts: mounts,
    readOnlyMounts: readOnlyMounts,
    input: input,
    timeout: timeout,
    cancel: cancel,
    onLog: onLog,
  );

  Future<RunResult> runProgram(
    List<String> command, {
    String? cwd,
    List<String> mounts = const [],
    List<String> readOnlyMounts = const [],
    Map<String, String> environment = const {},
    String? input,
    int cpus = 2,
    bool hostNetwork = false,
    Duration timeout = defaultTimeout,
    CancelToken? cancel,
    void Function(String line)? onLog,
  }) {
    final token = cancel ?? CancelToken();
    return work.track(
      token,
      () => _runContainer(
        command,
        cwd: cwd,
        mounts: mounts,
        readOnlyMounts: readOnlyMounts,
        cpus: cpus,
        hostNetwork: hostNetwork,
        environment: environment,
        input: input,
        timeout: timeout,
        cancel: token,
        onLog: onLog,
      ),
    );
  }

  Future<RunResult> _runContainer(
    List<String> command, {
    required String? cwd,
    required List<String> mounts,
    required List<String> readOnlyMounts,
    required int cpus,
    required bool hostNetwork,
    required Map<String, String> environment,
    required String? input,
    required Duration timeout,
    required CancelToken cancel,
    required void Function(String line)? onLog,
  }) async {
    final allMounts = {...this.mounts, ...mounts};
    final bad = [
      ...allMounts,
      ...readOnlyMounts,
      ?cwd,
    ].where((m) => m.contains(':') || m.contains('\n'));
    if (bad.isNotEmpty) {
      return RunResult(
        2,
        '',
        'Caminho recusado para o docker: "${bad.first}".',
      );
    }
    if (cancel.cancelled) {
      return RunResult(130, '', '', outcome: RunOutcome.cancelled);
    }
    final name =
        'platformapp-$pid-${DateTime.now().microsecondsSinceEpoch}-${_sequence++}';
    try {
      final ids = await Future.wait([
        Process.run('id', ['-u']),
        Process.run('id', ['-g']),
      ]);
      final argv = [
        'run',
        '--rm',
        '--name',
        name,
        // A imagem é baixada pelo app, com progresso: nunca escondida aqui.
        '--pull=never',
        if (input != null) '-i',
        '--memory=$memory',
        '--memory-swap=$memory',
        '--cpus=$cpus',
        // Só para alcançar o servidor JTAG do computador.
        if (hostNetwork) ...['--network', 'host'],
        '--user',
        '${ids[0].stdout}:${ids[1].stdout}'.replaceAll('\n', ''),
        for (final entry in {
          'HOME': '/tmp',
          'PYTHONUNBUFFERED': '1',
          ...this.environment,
          ...environment,
        }.entries) ...['-e', '${entry.key}=${entry.value}'],
        for (final m in allMounts) ...['-v', '$m:$m'],
        for (final m in readOnlyMounts) ...['-v', '$m:$m:ro'],
        if (cwd != null) ...['-w', cwd],
        image,
        ...command,
      ];
      return await _watch(argv, name, input, timeout, cancel, onLog);
    } on ProcessException catch (e) {
      return RunResult(127, '', 'Falha ao executar o docker: ${e.message}');
    }
  }

  Future<RunResult> _watch(
    List<String> argv,
    String name,
    String? input,
    Duration timeout,
    CancelToken? cancel,
    void Function(String line)? onLog,
  ) async {
    final process = await _start('docker', argv);
    const decoder = Utf8Decoder(allowMalformed: true);
    final out = process.stdout.transform(decoder).join();
    final err = StringBuffer();
    final errDone = process.stderr
        .transform(decoder)
        .transform(const LineSplitter())
        .forEach((line) {
          err.writeln(line);
          onLog?.call(line);
        });
    if (input != null) {
      try {
        process.stdin.write(input);
        await process.stdin.close();
      } on IOException {
        // O processo já saiu: o código de saída diz por quê.
      }
    }

    var outcome = RunOutcome.done;
    var exited = false;
    final code = process.exitCode.then((c) {
      exited = true;
      return c;
    });
    final timer = Completer<void>();
    final clock = Timer(timeout, timer.complete);
    await Future.any<void>([
      code,
      timer.future.then((_) => outcome = RunOutcome.timedOut),
      if (cancel != null)
        cancel.whenCancelled.then((_) => outcome = RunOutcome.cancelled),
    ]);
    clock.cancel();
    if (exited) {
      outcome = RunOutcome.done;
    } else {
      // O contêiner pode ainda não existir: tenta até o cliente sair.
      for (var i = 0; i < _killAttempts && !exited; i++) {
        final kill = await _start('docker', ['kill', name]);
        unawaited(kill.stdout.drain<void>());
        unawaited(kill.stderr.drain<void>());
        await kill.exitCode;
        await Future.any<void>([code, Future<void>.delayed(killInterval)]);
      }
      if (!exited) process.kill(ProcessSignal.sigkill);
    }
    final exit = await code;
    await errDone;
    return RunResult(exit, await out, '$err', outcome: outcome);
  }
}
