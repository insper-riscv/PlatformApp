import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/libraries.dart';
import 'package:platform_app/src/pages/editor_page.dart';
import 'package:platform_app/src/project.dart';
import 'package:platform_app/src/tools/runner.dart';
import 'package:platform_app/src/widgets/libraries_progress.dart';

import 'support.dart';

bool isBuildLibs(Call call) => call.command.contains('build-libs');

bool isGeneration(Call call) =>
    isBuildLibs(call) && !call.command.contains('--dry-run');

/// Um `build-libs` que ainda precisa gerar: a conferência não acha nada e a
/// geração responde [generation].
RunResult missing(Call call, [String generation = 'libs_generated']) =>
    fixtureResult(
      call.command.contains('--dry-run') ? 'libs_missing' : generation,
    );

void main() {
  late Directory root;

  setUp(() => root = tempDir(addTearDown));

  Project withSoftware() => makeProject(root, software: true);

  test('sem aplicação ou no formato antigo, nem consulta o Tools', () async {
    final runner = FakeRunner();
    for (final project in [
      makeProject(root),
      makeProject(tempDir(addTearDown), legacy: true, software: true),
    ]) {
      final outcome = await ProjectLibraries(runner).ensure(project);
      expect(outcome.state, LibrariesState.notNeeded);
    }
    expect(runner.calls, isEmpty);
  });

  test('na imagem ou no cache do projeto, só confere', () async {
    final project = withSoftware();
    for (final fixture in ['libs_image', 'libs_cached']) {
      final runner = FakeRunner((_, _, _) => fixtureResult(fixture));
      var generating = false;
      final outcome = await ProjectLibraries(runner)
          .ensure(project, onGenerating: () => generating = true);
      expect(outcome.state, LibrariesState.available, reason: fixture);
      expect(outcome.message, isEmpty);
      expect(generating, isFalse);
      expect(runner.calls.single.command, [
        'riscv-tools',
        '--root',
        project.workspace,
        'build-libs',
        '--platform',
        project.platformRelative,
        '--dry-run',
        '--json',
      ]);
      expect(runner.calls.single.mounts, [project.folder]);
      expect(runner.calls.single.cwd, project.workspace);
    }
  });

  test('o que falta é gerado depois do aviso', () async {
    final runner = FakeRunner((call, _, _) => missing(call));
    var calls = 0;
    final outcome = await ProjectLibraries(
      runner,
    ).ensure(withSoftware(), onGenerating: () => calls = runner.calls.length);
    expect(outcome.state, LibrariesState.generated);
    expect(outcome.message, contains('rv32im_zcb_zcmp/ilp32'));
    expect(calls, 1, reason: 'o aviso vem entre a conferência e a geração');
    expect(runner.calls.where(isGeneration), hasLength(1));
  });

  test('a falha do gerador volta com a causa', () async {
    final runner = FakeRunner((call, _, _) {
      if (call.command.contains('--dry-run')) {
        return fixtureResult('libs_missing');
      }
      return RunResult(
        1,
        fixtureText('libs_failed.json'),
        'libs-build: the picolibc build failed\n',
      );
    });
    final outcome = await ProjectLibraries(runner).ensure(withSoftware());
    expect(outcome.failed, isTrue);
    expect(outcome.message, contains('status 3'));
    expect(outcome.message, contains('the picolibc build failed'));
  });

  test('cancelar a geração vira uma falha, sem lançar', () async {
    final runner = FakeRunner((call, _, _) {
      if (call.command.contains('--dry-run')) {
        return fixtureResult('libs_missing');
      }
      return RunResult(137, '', '', outcome: RunOutcome.cancelled);
    });
    final outcome = await ProjectLibraries(runner).ensure(withSoftware());
    expect(outcome.failed, isTrue);
    expect(outcome.message, contains('cancelada'));
  });

  test('uma imagem sem o libs-build avisa sem tratar como falha', () async {
    final runner = FakeRunner((call, _, _) => missing(call, 'libs_no_builder'));
    final outcome = await ProjectLibraries(runner).ensure(withSoftware());
    expect(outcome.state, LibrariesState.noGenerator);
    expect(outcome.failed, isFalse);
    expect(outcome.message, contains('Atualize a imagem'));
  });

  test('uma imagem sem o build-libs não muda nada', () async {
    final runner = FakeRunner(
      (_, _, _) => RunResult(2, '', fixtureText('libs_old_image.txt')),
    );
    final outcome = await ProjectLibraries(runner).ensure(withSoftware());
    expect(outcome.state, LibrariesState.notNeeded);
    expect(outcome.message, isEmpty);
    expect(runner.calls, hasLength(1));
  });

  testWidgets('a barra segue a estimativa e depois deixa de prometer', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: LibrariesProgress())),
    );
    double? value() => tester
        .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
        .value;
    expect(find.textContaining('cerca de 2 minutos'), findsOneWidget);
    await tester.pump(const Duration(seconds: 60));
    expect(value(), 0.5);
    expect(find.text('1:00 de cerca de 2:00'), findsOneWidget);
    await tester.pump(const Duration(seconds: 90));
    expect(value(), isNull);
    expect(find.textContaining('mais que a estimativa'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('salvar gera o que falta, com a barra e o aviso', (tester) async {
    final generation = Completer<RunResult>();
    final runner = FakeRunner((call, _, _) {
      if (isGeneration(call)) return generation.future;
      if (isBuildLibs(call)) return fixtureResult('libs_missing');
      return fixtureResult(fixtureFor(call.command));
    });
    final project = withSoftware();
    await tester.binding.setSurfaceSize(const Size(1300, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: EditorPage(project: project, api: fakeApi(runner, root)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('action-generate')));
    // A barra sem fim e a da estimativa não deixam a tela assentar.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(LibrariesProgress), findsOneWidget);
    expect(find.textContaining('Gerando as bibliotecas'), findsOneWidget);
    expect(find.byKey(const ValueKey('cancel-operation')), findsOneWidget);

    generation.complete(fixtureResult('libs_generated'));
    await tester.pumpAndSettle();
    expect(find.byType(LibrariesProgress), findsNothing);
    expect(find.textContaining('geradas.'), findsOneWidget);
  });
}
