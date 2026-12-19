import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/tools/envelope.dart';
import 'package:platform_app/src/tools/models.dart';
import 'package:platform_app/src/tools/runner.dart';

import 'support.dart';

ToolsError _error(RunResult result) {
  try {
    parseReply(result);
  } on ToolsError catch (e) {
    return e;
  }
  fail('parseReply não falhou');
}

void main() {
  test('uma resposta que deu certo traz os dados e a versão do Tools', () {
    final reply = parseReply(fixtureResult('show'));
    expect(reply.toolsVersion, isNotEmpty);
    final view = PlatformView(reply.data);
    expect(view.board, 'de0-cv');
    expect(view.revision, startsWith('sha256:'));
    expect(
      view.regions.map((r) => r.name),
      containsAll(['BOOT_MEMORY', 'INSTR', 'DATA']),
    );
  });

  test('cada erro do contrato chega com o seu código e os achados', () {
    for (final code in [
      'exists',
      'unknown_board',
      'unavailable_target',
      'unsupported_schema',
      'check_failed',
      'stale_revision',
    ]) {
      expect(_error(fixtureResult('err_$code')).code, code);
    }
    final failed = _error(fixtureResult('err_check_failed'));
    expect(failed.problems.single.code, 'console');
    expect(failed.problems.single.path, ['peripherals', 'UART']);
  });

  test('schema_version diferente é recusado com uma mensagem clara', () {
    final other = fixtureText('show.json')
        .replaceFirst('"schema_version": 1', '"schema_version": 2');
    final e = _error(RunResult(0, other, ''));
    expect(e.code, 'unsupported_schema');
    expect(e.message, contains('2'));
  });

  test('campos desconhecidos são ignorados', () {
    final more = fixtureText('check.json').replaceFirst('{', '{"novo": 1,');
    expect(parseReply(RunResult(0, more, '')).data['passed'], isTrue);
  });

  test('uma imagem sem os comandos JSON pede a atualização', () {
    final e = _error(RunResult(2, '', fixtureText('old_image.txt')));
    expect(e.code, 'unsupported_tools');
    expect(e.message, contains(minimumTools));
  });

  test(
    'falha do Docker, cancelamento, tempo limite e saída que não é JSON',
    () {
      expect(_error(RunResult(125, '', 'No such image')).code, 'docker');
      expect(
        _error(RunResult(137, '', '', outcome: RunOutcome.cancelled)).code,
        'cancelled',
      );
      expect(
        _error(RunResult(137, '', '', outcome: RunOutcome.timedOut)).code,
        'timeout',
      );
      expect(_error(RunResult(1, 'Traceback', '')).code, 'invalid_reply');
    },
  );

  test('o describe real é lido', () {
    final d = BaseDescription(parseReply(fixtureResult('describe')).data);
    expect(d.boards, hasLength(6));
    expect(d.target('fpga')!.available, isTrue);
    expect(d.target('asic')!.available, isTrue);
    expect(d.board('de0-cv')!.memorySupport!.sharedChips, ['sdram']);
    expect(d.board('de0-cv')!.peripherals.map((o) => o.name), contains('ledr'));
    expect(d.board('de0-cv')!.pins, isNotEmpty);
    expect(d.profiles.valid, contains('rv32im'));
    expect(d.kinds.map((k) => k.kind), contains('ps2'));
    expect(d.romMultiple, 8192);
  });

  test('o estado da base sem cópia e com cópia', () {
    expect(BaseStatus(fixtureData('base_status_absent')).present, isFalse);
    final base = BaseStatus(fixtureData('base_status'));
    expect(base.present, isTrue);
    expect(base.source, '/work/Platform');
    expect(base.modules.keys, containsAll(['Core', 'Memory']));
  });
}
