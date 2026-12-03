import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/tools/envelope.dart';
import 'package:platform_app/src/tools/models.dart';
import 'package:platform_app/src/tools/runner.dart';

import 'support.dart';

void main() {
  late Directory root;
  late FakeRunner runner;

  setUp(() {
    root = tempDir(addTearDown);
    runner = FakeRunner();
  });

  test('o describe real oferece o alvo asic, sem placa', () {
    final target = BaseDescription(fixtureData('asic_describe'))
        .target('asic')!;
    expect(target.available, isTrue);
    expect(target.needsBoard, isFalse);
    expect(target.peripherals.map((o) => o.name), contains('uart'));
  });

  test('uma netlist reprovada é uma resposta com o relatório', () async {
    runner.answer = (_, _, _) => fixtureResult('asic_check_failed');
    final answer = await fakeApi(runner, root).asicCheck(makeProject(root));
    expect(answer.value.passed, isFalse);
    expect(answer.value.cells, isNotNull);
    expect(answer.problems.map((p) => p.code), contains('tristate'));
    expect(
      runner.calls.single.command,
      containsAllInOrder(['asic', 'check', '--platform']),
    );
  });

  test('um Tools sem o asic diz a versão necessária', () async {
    final api = fakeApi(
      FakeRunner((_, _, _) => RunResult(2, '', 'invalid choice')),
      root,
    );
    await expectLater(
      api.asicCheck(makeProject(root)),
      throwsA(
        isA<ToolsError>().having(
          (e) => e.message,
          'message',
          contains(minimumAsicTools),
        ),
      ),
    );
  });
}
