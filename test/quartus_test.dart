import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/pages/editor_page.dart';
import 'package:platform_app/src/project.dart';
import 'package:platform_app/src/quartus.dart';
import 'package:platform_app/src/tools/runner.dart';

import 'support.dart';

/// Grava os resumos que o Quartus deixaria depois de compilar.
void writeSummaries(Project project, {required String slack}) {
  File(project.configFile)
      .writeAsStringSync('quartus:\n  project_dir: build/meu-projeto\n');
  final output = Directory(
    p.join(project.workspace, 'build/meu-projeto/output_files'),
  )..createSync(recursive: true);
  File(p.join(output.path, 'x.fit.summary')).writeAsStringSync(
    'Logic utilization (in ALMs) : 7,937 / 18,480 ( 43 % )\n',
  );
  File(
    p.join(output.path, 'x.sta.summary'),
  ).writeAsStringSync("Type  : Setup 'clk'\nSlack : $slack\nTNS   : 0.000\n");
}

void main() {
  late Directory root;

  setUp(() => root = tempDir(addTearDown));

  Quartus install() {
    final bin = Directory(p.join(root.path, 'q', '25.1std', 'quartus', 'bin'))
      ..createSync(recursive: true);
    File(p.join(bin.path, 'quartus_sh')).createSync();
    return Quartus(p.join(root.path, 'q'), '25.1std');
  }

  test('acha o Quartus pelo ambiente e recusa o que não serve', () {
    final quartus = install();
    final found = Quartus.find({'QUARTUS_ROOT': quartus.root});
    expect(found?.bin, quartus.bin);
    expect(
      Quartus.find({'QUARTUS_ROOT': quartus.root, 'QUARTUS_VERSION': '1.0'}),
      isNull,
    );
    expect(Quartus.find({'QUARTUS_ROOT': 'relativo'}), isNull);
  });

  test('o resumo diz a ocupação e acusa a folga negativa', () {
    final project = makeProject(root);
    expect(FpgaSummary.read(project), isNull);
    writeSummaries(project, slack: '1.677');
    expect(FpgaSummary.read(project)!.text, contains('7,937'));
    expect(FpgaSummary.read(project)!.text, contains('O tempo fechou.'));
    writeSummaries(project, slack: '-1.236');
    expect(FpgaSummary.read(project)!.negativeSlacks, 1);
    expect(FpgaSummary.read(project)!.text, contains('NÃO fechou'));
  });

  testWidgets('compilar a FPGA monta o Quartus só para leitura', (
    tester,
  ) async {
    final quartus = install();
    final project = makeProject(root);
    writeSummaries(project, slack: '0.100');
    final runner = FakeRunner((call, _, _) {
      if (call.command.first != 'riscv-tools') return RunResult(0, '', '');
      return fixtureResult(fixtureFor(call.command));
    });
    await tester.binding.setSurfaceSize(const Size(1300, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: EditorPage(
          project: project,
          api: fakeApi(runner, root),
          quartus: quartus,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Programas'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Compilar a FPGA'));
    await tester.pumpAndSettle();

    final call = runner.calls.last;
    expect(call.command, containsAllInOrder(['project', 'build', '--dir']));
    expect(call.command.last, project.folder);
    expect(call.mounts, [project.folder]);
    expect(call.readOnlyMounts, [quartus.root]);
    expect(call.environment['QUARTUS_BIN'], quartus.bin);
    expect(find.textContaining('O tempo fechou.'), findsOneWidget);
  });

  testWidgets('gravar pergunta antes e só então fala com a placa', (
    tester,
  ) async {
    final quartus = install();
    final project = makeProject(root);
    final mif = File(p.join(project.workspace, 'build/real/ola.mif'))
      ..createSync(recursive: true);
    var flashAnswer = RunResult(0, '', '');
    final runner = FakeRunner((call, _, _) {
      if (call.command.first == 'sh') return flashAnswer;
      return fixtureResult(fixtureFor(call.command));
    });
    await tester.binding.setSurfaceSize(const Size(1300, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: EditorPage(
          project: project,
          api: fakeApi(runner, root),
          quartus: quartus,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Programas'));
    await tester.pumpAndSettle();
    final flash = find.widgetWithText(FilledButton, 'Gravar a placa');
    Iterable<Call> board() =>
        runner.calls.where((c) => c.command.first == 'sh');

    // Sem programa escolhido não há o que gravar.
    expect(tester.widget<FilledButton>(flash).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('board-program')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ola').last);
    await tester.pumpAndSettle();

    await tester.tap(flash);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(board(), isEmpty);

    await tester.tap(flash);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Gravar'));
    await tester.pumpAndSettle();
    final call = board().single;
    expect(
      call.command,
      containsAllInOrder(['project', 'flash', mif.path, '--dir']),
    );
    expect(call.hostNetwork, isTrue);
    expect(call.mounts, [project.folder, '/tmp']);
    expect(call.environment['RISCV_TOOLS_HOST'], shortHostName());
    expect(find.textContaining('Placa gravada.'), findsOneWidget);

    flashAnswer = RunResult(1, '', 'project: x; prepare Tests first');
    await tester.tap(find.widgetWithText(FilledButton, 'Conferir na placa'));
    await tester.pumpAndSettle();
    expect(
      board().last.command,
      containsAllInOrder(['run', '--skip-reconfigure', '--only', 'ola']),
    );
    expect(find.textContaining('dev_tools é antiga'), findsOneWidget);
  });
}
