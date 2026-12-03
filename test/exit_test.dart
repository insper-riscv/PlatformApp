import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/exit_guard.dart';
import 'package:platform_app/src/project_create.dart';
import 'package:platform_app/src/tools/api.dart';
import 'package:platform_app/src/tools/envelope.dart';
import 'package:platform_app/src/tools/runner.dart';

import 'support.dart';

void main() {
  test(
    'encerrar no meio de uma criação apaga a pasta provisória antes de voltar',
    () async {
      final root = tempDir(addTearDown);
      final projects = p.join(root.path, 'projetos');
      final started = Completer<void>();
      final runner = FakeRunner((call, _, cancel) async {
        final staging = call.command[call.command.indexOf('--dir') + 1];
        File(p.join(staging, 'meio')).writeAsStringSync('meio');
        started.complete();
        await cancel!.whenCancelled;
        return RunResult(137, '', '', outcome: RunOutcome.cancelled);
      });
      final creating = expectLater(
        ProjectDraft.start(
          fakeApi(runner, root),
          {'name': 'x'},
          projects,
          operation: Operation(cancel: CancelToken()),
        ),
        throwsA(isA<ToolsError>().having((e) => e.code, 'code', 'cancelled')),
      );
      await started.future;
      await runner.work.shutdown();
      expect(Directory(projects).listSync(), isEmpty);
      await creating;
    },
  );

  test('encerrar apaga o rascunho que espera o usuário', () async {
    final work = RunningWork();
    var discarded = false;
    work.cleanups.add(() => discarded = true);
    await work.shutdown();
    expect(discarded, isTrue);
  });

  test('depois de encerrar, nada novo começa', () async {
    final started = <List<String>>[];
    final runner = ToolsRunner(
      start: (executable, args) {
        started.add(args);
        return Process.start('true', const []);
      },
    );
    await runner.work.shutdown();
    final result = await runner.run(['describe']);
    expect(result.outcome, RunOutcome.cancelled);
    expect(started, isEmpty);
  });

  test('um trabalho que não termina não prende o fechamento', () async {
    final work = RunningWork();
    final never = Completer<void>();
    unawaited(work.track(CancelToken(), () => never.future));
    await work.shutdown(limit: const Duration(milliseconds: 10));
    never.complete();
  });

  testWidgets('o pedido de fechar a janela encerra o que está em andamento', (
    tester,
  ) async {
    final work = RunningWork();
    final cancel = CancelToken();
    unawaited(work.track(cancel, () => cancel.whenCancelled));
    await tester.pumpWidget(
      ExitGuard(work: () => work, child: const SizedBox()),
    );
    final response = await tester.binding.handleRequestAppExit();
    expect(response.name, 'exit');
    expect(cancel.cancelled, isTrue);
  });
}
