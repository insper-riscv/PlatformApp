import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/tools/runner.dart';

class _Sink implements IOSink {
  final StringBuffer text = StringBuffer();

  @override
  void write(Object? object) => text.write(object);

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Process implements Process {
  final out = StreamController<List<int>>();
  final err = StreamController<List<int>>();
  final code = Completer<int>();
  final input = _Sink();
  bool killed = false;

  void finish(int exit) {
    if (code.isCompleted) return;
    code.complete(exit);
    out.close();
    err.close();
  }

  @override
  Stream<List<int>> get stdout => out.stream;
  @override
  Stream<List<int>> get stderr => err.stream;
  @override
  IOSink get stdin => input;
  @override
  Future<int> get exitCode => code.future;
  @override
  int get pid => 1;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killed = true;
    finish(-9);
    return true;
  }
}

/// Um `docker` falso: o `run` fica aberto até o teste encerrar ou matar.
class _Docker {
  final List<List<String>> calls = [];
  final process = _Process();
  final started = Completer<void>();

  /// O `docker kill` encerra o contêiner.
  bool killWorks = true;

  Future<Process> start(String executable, List<String> args) async {
    calls.add([executable, ...args]);
    if (args.first == 'run') {
      started.complete();
      return process;
    }
    if (killWorks) process.finish(137);
    return _Process()..finish(0);
  }

  List<String> get run => calls.first;
  String get name => run[run.indexOf('--name') + 1];
}

ToolsRunner _runner(_Docker docker) => ToolsRunner(
  start: docker.start,
  killInterval: const Duration(milliseconds: 5),
);

void main() {
  test(
    'roda num contêiner com nome, sem baixar imagem, com as pastas montadas',
    () async {
      final docker = _Docker();
      final future = _runner(docker).run(
        ['platform', 'apply'],
        cwd: '/projetos/a b',
        mounts: ['/projetos/a b'],
        input: '{"x":1}',
      );
      await docker.started.future;
      docker.process.finish(0);
      final result = await future;
      expect(result.ok, isTrue);
      expect(
        docker.run,
        containsAll([
          '--rm',
          '--pull=never',
          '-i',
          '/projetos/a b:/projetos/a b',
        ]),
      );
      expect(docker.name, startsWith('platformapp-'));
      expect(docker.run.sublist(docker.run.length - 4), [
        toolsImage,
        'riscv-tools',
        'platform',
        'apply',
      ]);
      expect(docker.process.input.text.toString(), '{"x":1}');
    },
  );

  test('entrega o andamento linha a linha enquanto roda', () async {
    final docker = _Docker();
    final lines = <String>[];
    final seen = Completer<void>();
    final future = _runner(docker).run(
      ['x'],
      onLog: (line) {
        lines.add(line);
        if (!seen.isCompleted) seen.complete();
      },
    );
    await docker.started.future;
    docker.process.err.add(utf8.encode('==> Quartus project\nparcial'));
    await seen.future;
    expect(lines, ['==> Quartus project']);
    expect(docker.process.code.isCompleted, isFalse);
    docker.process.out.add(utf8.encode('{}'));
    docker.process.finish(0);
    final result = await future;
    expect(result.out, '{}');
    expect(lines, ['==> Quartus project', 'parcial']);
  });

  test('cancelar mata o contêiner pelo nome', () async {
    final docker = _Docker();
    final cancel = CancelToken();
    final future = _runner(docker).run(['x'], cancel: cancel);
    await docker.started.future;
    cancel.cancel();
    final result = await future;
    expect(result.outcome, RunOutcome.cancelled);
    expect(result.ok, isFalse);
    expect(docker.calls[1], ['docker', 'kill', docker.name]);
    expect(docker.process.killed, isFalse);
  });

  test(
    'o tempo limite mata o contêiner e, se não adiantar, o cliente',
    () async {
      final docker = _Docker()..killWorks = false;
      final result = await _runner(docker)
          .run(['x'], timeout: const Duration(milliseconds: 20));
      expect(result.outcome, RunOutcome.timedOut);
      expect(docker.calls.where((c) => c[1] == 'kill'), isNotEmpty);
      expect(docker.process.killed, isTrue);
    },
  );

  test('um pedido já cancelado não inicia nada', () async {
    final docker = _Docker();
    final result = await _runner(docker)
        .run(['x'], cancel: CancelToken()..cancel());
    expect(result.outcome, RunOutcome.cancelled);
    expect(docker.calls, isEmpty);
  });

  test('caminhos que o docker leria errado são recusados', () async {
    final docker = _Docker();
    final result = await _runner(docker).run(['x'], mounts: ['/a:b']);
    expect(result.ok, isFalse);
    expect(docker.calls, isEmpty);
  });
}
