import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/memory_model.dart';
import 'package:platform_app/src/peripherals.dart';
import 'package:platform_app/src/tools.dart';
import 'package:platform_app/src/yaml_text.dart';

String get _repo => 'test/fixtures/base';

BoardInfo? get _de0cv => BoardInfo.read(_repo, 'de0-cv');

PeripheralInstance _inst(String name, String kind, int? address, String size, {String? role, Object? groups}) =>
    PeripheralInstance(name: name, kind: kind, address: address, size: size, role: role, groups: groups);

void main() {
  reservedAndSuggestedTest();
  serialPinsTest();
  tools138Tests();
  pinConflictTest();
  singleKindTest();
  groupTests();
  test('expandSignals segue a ordem do Tools', () {
    expect(expandSignals('SW[2:0]'), ['SW[2]', 'SW[1]', 'SW[0]']);
    expect(expandSignals('CLOCK_50'), ['CLOCK_50']);
    expect(expandSignals('HEX[1:0][1:0]'), ['HEX1[1]', 'HEX1[0]', 'HEX0[1]', 'HEX0[0]']);
    expect(expandSignals('HEX[5:0][6:0]').length, 42);
  });

  test('endereços digitados', () {
    expect(parseAddress('0x80001000'), 0x80001000);
    expect(parseAddress(' 0XB0000000 '), 0xB0000000);
    expect(parseAddress('4096'), 4096);
    expect(parseAddress('0x8000_1000'), 0x80001000);
    expect(parseAddress('xyz'), isNull);
    expect(parseAddress(''), isNull);
    expect(hex(0x2000), '0x00002000');
  });

  group('instâncias', () {
    test('nomes livres: TIMER0, TIMER1…', () {
      expect(nextName('timer', null, []), 'TIMER0');
      expect(nextName('timer', null, ['TIMER0', 'TIMER1']), 'TIMER2');
      expect(nextName('timer', null, ['TIMER1']), 'TIMER0');
      expect(nextName('gpio', 'leds', ['LEDS0']), 'LEDS1');
      expect(nextName('seg_display', null, []), 'SEG_DISPLAY0');
    });

    test('o kind e o papel vêm do nome quando o molde não traz kind', () {
      expect(kindFromName('SWITCHES'), (kind: 'gpio', role: 'switches'));
      expect(kindFromName('KEYS'), (kind: 'gpio', role: 'keys'));
      expect(kindFromName('DISPLAY'), (kind: 'seg_display', role: 'display'));
      expect(kindFromName('TIMER1'), (kind: 'timer', role: null));
      expect(kindFromName('LEDR'), (kind: 'gpio', role: 'leds'));
      expect(kindFromName('XYZ'), isNull);
    });

    test('ler as instâncias de um platform.yaml', () {
      final doc = {
        'peripherals': {
          'TIMER0': {'kind': 'timer', 'base': 0x80006000, 'size': 64},
          'TIMER1': {'kind': 'timer', 'base': 0x80006100, 'size': 64},
          'DISPLAY': {'base': 0xD0000000, 'size': 16},
        },
      };
      final list = instancesOf(doc);
      expect(list.map((i) => i.name), ['TIMER0', 'TIMER1', 'DISPLAY']);
      expect(list.map((i) => i.kind), ['timer', 'timer', 'seg_display']);
      expect(list[1].address, 0x80006100);
      expect(list[2].role, 'display');
      expect(list[2].groups, 'all');
    });
  });

  group('checkPeripherals', () {
    final segments = [
      (name: 'BOOT_MEMORY', base: 0, bytes: 4096),
      (name: 'Memória de Dados', base: 0x40000000, bytes: 64 << 20),
    ];
    Map<String, String> check(List<PeripheralInstance> l, {int bits = 32}) => checkPeripherals(l, bits, segments);

    test('dois timers em endereços diferentes valem', () {
      expect(check([
        _inst('TIMER0', 'timer', 0x80006000, '64'),
        _inst('TIMER1', 'timer', 0x80006100, '64'),
      ]), isEmpty);
    });

    test('desalinhado, inválido e fora do espaço', () {
      expect(check([_inst('CLINT', 'clint', 0xE0001000, '64K')])['CLINT'], contains('múltiplo'));
      expect(check([_inst('UART', 'uart', null, '16')])['UART'], contains('inválido'));
      expect(check([_inst('PLIC', 'plic', 0xFFC00000 + 0x400000, '4M')])['PLIC'], contains('passa do espaço'));
    });

    test('nome inválido e repetido', () {
      expect(check([_inst('1TIMER', 'timer', 0x80000000, '64')])['1TIMER'], contains('Nome inválido'));
      final r = check([_inst('T', 'timer', 0x80000000, '64'), _inst('T', 'timer', 0x80000100, '64')]);
      expect(r['T'], contains('Já existe'));
    });

    test('sobreposição com outro periférico e com a memória', () {
      expect(
        check([_inst('A', 'timer', 0x80006000, '64'), _inst('B', 'timer', 0x80006000, '64')])['B'],
        contains('Sobrepõe A'),
      );
      expect(check([_inst('UART', 'uart', 0x40000000, '16')])['UART'], contains('Memória de Dados'));
      expect(check([_inst('UART', 'uart', 0, '16')])['UART'], contains('BOOT_MEMORY'));
    });

    test('a janela maior que o espaço é recusada', () {
      expect(check([_inst('PLIC', 'plic', 0x400000, '4M')], bits: 22)['PLIC'], contains('passa do espaço'));
    });
  });

  test('suggestAddress devolve o primeiro endereço livre e alinhado da metade de cima', () {
    final segments = [(name: 'RAM', base: 0x40000000, bytes: 0x1000)];
    expect(suggestAddress(16, 32, [], segments), 0x80000000);
    expect(suggestAddress(16, 32, [(base: 0x80000000, end: 0x80000010)], segments), 0x80000010);
    expect(suggestAddress(64 * 1024, 32, [(base: 0x80000000, end: 0x80000010)], segments), 0x80010000);
  });

  test('só timer, gpio e seg_display levam kind; o resto é janela com nome fixo', () {
    final map = peripheralMap([
      _inst('UART0', 'uart_jtag', 0xC0000000, '1K'),
      _inst('CLINT0', 'clint', 0xE0000000, '64K'),
      _inst('HEX0', 'seg_display', 0x80005000, '16', role: 'display', groups: 'all'),
    ]);
    expect(map.keys, ['UART', 'CLINT', 'HEX0']);
    expect(map['UART'], {'base': 0xC0000000, 'size': '1K'});
    expect(map['HEX0'], {'kind': 'seg_display', 'role': 'display', 'base': 0x80005000, 'groups': 'all'});
  });

  test('a UART é uma só, e o console diz se é JTAG ou pinos', () {
    final two = [_inst('UART', 'uart_jtag', 0xC0000000, '1K'), _inst('UART_B', 'uart_pins', 0xC0001000, '1K')];
    expect(checkPeripherals(two, 32, const []).containsKey('UART_B'), isTrue);
    final yaml = YamlText('console: jtag\nperipherals: {}\n');
    final doc = yaml.parse();
    applyPeripherals(yaml, doc, [_inst('UART', 'uart_pins', 0xC0000000, '1K')], BoardInfo('x', '', '', const {}, const [], const []));
    expect(yaml.text, contains('console: pinos'));
    final back = instancesOf(yaml.parse());
    expect(back.single.kind, 'uart_pins');
  });

  test('SRAM e NOR da DE2-115 também saem em bytes', () {
    expect(formatBytes(memoryChipBytes('IS61WV102416BLL-10', 1)!), '2 MiB');
    expect(formatBytes(memoryChipBytes('S29GL064N90', 1)!), '8 MiB');
  });

  test('o tamanho da SDRAM sai do nome do chip, vezes a quantidade', () {
    expect(formatBytes(memoryChipBytes('IS42S16320D-7', 1)!), '64 MiB');
    expect(formatBytes(memoryChipBytes('IS42S16320B-7', 2)!), '128 MiB');
    expect(formatBytes(memoryChipBytes('IS42S16160B-7', 1)!), '32 MiB');
    expect(formatBytes(memoryChipBytes('AS4C4M16SA-7BCN', 1)!), '8 MiB');
    expect(memoryChipBytes('desconhecido', 1), isNull);
  });

  test('a lista da placa traz vídeo, áudio, SD, ADC e os papéis de E/S', () {
    final board = BoardInfo('x', '', '', const {'leds': 'LED[7:0]'}, const [], [
      (name: 'HDMI_TX_D0', pin: 'A1', confirmed: 'manual'),
      (name: 'HDMI_I2S', pin: 'A2', confirmed: 'manual'),
      (name: 'SD_CLK', pin: 'A3', confirmed: 'manual'),
      (name: 'ADC_SCK', pin: 'A4', confirmed: 'manual'),
      (name: 'GPIO_0[0]', pin: 'A5', confirmed: 'manual'),
    ]);
    final labels = [for (final f in boardFeatures(board)) f.label];
    expect(labels, containsAll(['LEDs', 'Vídeo HDMI', 'Áudio HDMI (I2S)', 'Cartão SD', 'ADC']));
    expect(boardFeatures(board).firstWhere((f) => f.label == 'Header GPIO').supported, isFalse);
    expect(boardFeatures(board).firstWhere((f) => f.label == 'Cartão SD').supported, isTrue);
  });

  test('o mapa peripherals sai no formato do alvo, com kind', () {
    final map = peripheralMap([
      _inst('TIMER0', 'timer', 0x80006000, '64'),
      _inst('TIMER1', 'timer', 0x80006100, '64'),
      _inst('LEDS0', 'gpio', 0x80002000, '640', role: 'leds', groups: 'solo'),
    ]);
    expect(emitLines(map, 2).join('\n'), '''
  TIMER0:
    kind: timer
    base: 0x80006000
    size: 64
  TIMER1:
    kind: timer
    base: 0x80006100
    size: 64
  LEDS0:
    kind: gpio
    role: leds
    base: 0x80002000
    groups: solo''');
    // O que se escreve volta igual quando lido de novo.
    final back = peripheralsOf(YamlText('peripherals:\n${emitLines(map, 2).join('\n')}\n').parse());
    expect(back['TIMER1']!['kind'], 'timer');
    expect(back['LEDS0']!['groups'], 'solo');
  });

  group('tamanho do bloco', () {
    test('gpio leva 64 bytes por grupo e seg_display uma palavra por grupo', () {
      final board = _de0cv;
      if (board == null) fail('falta um dado em test/fixtures');
      expect(sizeFor(_inst('L', 'gpio', 0, '0', role: 'leds', groups: 'all'), board), '64');
      expect(sizeFor(_inst('L', 'gpio', 0, '0', role: 'leds', groups: 'solo'), board), '640');
      expect(sizeFor(_inst('K', 'gpio', 0, '0', role: 'keys', groups: 'pairs'), board), '128');
      expect(sizeFor(_inst('D', 'seg_display', 0, '0', role: 'display', groups: 'all'), board), '16');
      expect(sizeFor(_inst('D', 'seg_display', 0, '0', role: 'display', groups: 'solo'), board), '24');
      expect(sizeFor(_inst('T', 'timer', 0, '0'), board), '64');
    });

  });

  test('pinos reais da DE0-CV, por papel', () {
    final board = _de0cv;
    if (board == null) fail('falta um dado em test/fixtures');
    final sw = pinsOf(_inst('S', 'gpio', 0, '64', role: 'switches'), board);
    expect(sw.length, 10);
    expect(sw.last, (signal: 'SW[0]', pin: 'U13'));
    final leds = pinsOf(_inst('L', 'gpio', 0, '64', role: 'leds'), board);
    expect(leds.length, 10);
    expect(leds.last, (signal: 'LEDR[0]', pin: 'AA2'));
    expect(pinsOf(_inst('D', 'seg_display', 0, '16'), board).length, 42);
    expect(pinsOf(_inst('T', 'timer', 0, '64'), board), isEmpty);
    expect(boardHas('gpio', 'leds', board), isTrue);
    expect(boardHas('uart_pins', null, board), board.uart.isNotEmpty, reason: 'a serial em pinos só existe se a placa tem UART');
    expect(roleCount('leds', board), 10);
  });

  test('o PS/2 da DE0-CV: teclado e mouse têm dois pinos cada', () {
    final board = _de0cv;
    if (board == null) fail('falta um dado em test/fixtures');
    expect(pinsOf(_inst('K', 'ps2_keyboard', 0, '16'), board).map((e) => e.signal), ['PS2_CLK', 'PS2_DAT']);
    expect(pinsOf(_inst('M', 'ps2_mouse', 0, '32'), board).map((e) => e.signal), ['PS2_CLK2', 'PS2_DAT2']);
    expect(boardHas('ps2_keyboard', null, board), isTrue);
  });

  test('a DE2-115 nomeia as portas PS/2 pela porta 1 e pela porta 2', () {
    final board = BoardInfo('DE2-115', '', '', {}, [], [
      (name: 'PS2_CLK', pin: 'G6', confirmed: 'manual'),
      (name: 'PS2_DAT', pin: 'H5', confirmed: 'manual'),
      (name: 'PS2_CLK2', pin: 'G5', confirmed: 'manual'),
      (name: 'PS2_DAT2', pin: 'F5', confirmed: 'manual'),
    ]);
    expect(ps2Pins(board, mouse: false).map((e) => e.signal), ['PS2_CLK', 'PS2_DAT']);
    expect(ps2Pins(board, mouse: true).map((e) => e.signal), ['PS2_CLK2', 'PS2_DAT2']);
  });

  test('o vídeo usa os pinos do prefixo de io.video.signals', () {
    final board = BoardInfo('DE0-CV', '', '', {}, [], [
      (name: 'VGA_R[0]', pin: 'A1', confirmed: 'repo'),
      (name: 'VGA_HS', pin: 'B2', confirmed: 'repo'),
      (name: 'LEDR[0]', pin: 'AA2', confirmed: 'repo'),
    ], video: {'kind': 'vga', 'signals': 'VGA', 'default_mode': '640x480@60'});
    expect(boardHas('video', null, board), isTrue);
    expect(pinsOf(_inst('V', 'video', 0, '256K'), board).map((e) => e.signal), ['VGA_R[0]', 'VGA_HS']);
    expect(boardHas('video', null, BoardInfo('x', '', '', {}, [], [])), isFalse);
  });

  test('o display da DE0-CV tem 6 dígitos de 7 pinos', () {
    final board = _de0cv;
    if (board == null) fail('falta um dado em test/fixtures');
    final groups = groupPins('display', pinsOf(_inst('D', 'seg_display', 0, '16'), board));
    expect(groups.length, 6);
    expect(groups.first.name, 'HEX5');
    expect(groups.every((g) => g.pins.length == 7), isTrue);
  });

  test('aplicar as instâncias no platform.yaml do PR', () {
    final yaml = YamlText(File('test/fixtures/de0-cv.platform.yaml').readAsStringSync());
    final doc = yaml.parse();
    final board = _de0cv;
    if (board == null) fail('falta um dado em test/fixtures');
    final instances = [
      _inst('LEDS0', 'gpio', 0x80002000, '64', role: 'leds', groups: 'all'),
      _inst('SWITCHES', 'gpio', 0x80003000, '64', role: 'switches', groups: 'all'),
      _inst('TIMER0', 'timer', 0x80006000, '64'),
      _inst('TIMER1', 'timer', 0x80006100, '64'),
      _inst('FLASH_CTRL', 'flash_ctrl', 0xB0000000, '64'),
      _inst('UART', 'uart', 0xC0000000, '16'),
      _inst('CLINT', 'clint', 0xE0000000, '64K'),
      _inst('PLIC', 'plic', 0xF0000000, '4M'),
    ];
    final segments = segmentsOf((doc['memory'] as Map).cast<String, dynamic>());
    expect(checkPeripherals(instances, 32, segments), isEmpty);
    applyPeripherals(yaml, doc, instances, board);
    final after = yaml.parse();
    final back = peripheralsOf(after);
    expect(back.keys, ['LEDS0', 'SWITCHES', 'TIMER0', 'TIMER1', 'FLASH_CTRL', 'UART', 'CLINT', 'PLIC']);
    expect(back['TIMER1']!['base'], 0x80006100);
    expect(back['TIMER1']!['kind'], 'timer');
    expect(back['LEDS0']!['role'], 'leds');
    expect(after['interrupts'], doc['interrupts']);
    expect(after['clocks'], doc['clocks']);
    final io = after['io'] as Map;
    expect(io['leds'], {'count': 10, 'need': 'required'});
    final out = Platform.environment['EDIT_OUT'];
    if (out != null) File(out).writeAsStringSync(yaml.text);
  });
}

void groupTests() {
  group('agrupamento explícito', () {
    test('os atalhos se expandem e a lista explícita fica como está', () {
      expect(expandGroups('all', 4), [[0, 1, 2, 3]]);
      expect(expandGroups('solo', 3), [[0], [1], [2]]);
      expect(expandGroups('pairs', 5), [[0, 1], [2, 3], [4]]);
      expect(expandGroups('trios', 4), [[0, 1, 2], [3]]);
      expect(expandGroups([[3, 2, 1, 0], [4, 5]], 6), [[3, 2, 1, 0], [4, 5]]);
      expect(expandGroups('all', 0), isEmpty);
    });

    test('só quatro de seis dígitos: os outros ficam desligados', () {
      const groups = [[0, 1, 2, 3]];
      expect(groupsProblem(groups, 6), isNull);
      expect(expandGroups(groups, 6).expand((g) => g).toSet(), {0, 1, 2, 3});
    });

    test('um quarteto e um par com o pino 4 desligado', () {
      expect(groupsProblem([[0, 1, 2, 3], [5, 6]], 8), isNull);
    });

    test('índice que a placa não tem, repetido, vazio e grande demais', () {
      expect(groupsProblem([[0, 6]], 6), contains('não tem o pino 6'));
      expect(groupsProblem([[0, 1], [1, 2]], 6), contains('dois grupos'));
      expect(groupsProblem([[]], 6), contains('Nenhum pino ligado'));
      expect(groupsProblem([<int>[], [0]], 6), contains('vazio'));
      expect(groupsProblem([[for (var i = 0; i < 33; i++) i]], 40), contains('32'));
      expect(groupsProblem('all', 0), contains('Nenhum pino ligado'));
      expect(groupsProblem('solo', 10), isNull);
    });

    test('o texto do agrupamento vai e volta', () {
      expect(groupsText('solo'), 'solo');
      expect(groupsText([[0, 1, 2, 3], [4, 5]]), '[[0,1,2,3],[4,5]]');
      expect(parseGroupsText('solo'), 'solo');
      expect(parseGroupsText(' [[0,1],[2,3]] '), [[0, 1], [2, 3]]);
      expect(parseGroupsText('[[3,2,1,0]]'), [[3, 2, 1, 0]]);
      expect(parseGroupsText('[]'), <List<int>>[]);
      expect(parseGroupsText('[[a]]'), isNull);
      expect(parseGroupsText('xyz'), isNull);
    });

    test('o tamanho do bloco segue o número de grupos', () {
      final board = _de0cv;
      if (board == null) fail('falta um dado em test/fixtures');
      expect(sizeFor(_inst('L', 'gpio', 0, '0', role: 'leds', groups: [[0, 1, 2, 3], [4, 5]]), board), '128');
      expect(sizeFor(_inst('D', 'seg_display', 0, '0', role: 'display', groups: [[0, 1, 2, 3]]), board), '16');
      expect(sizeFor(_inst('D', 'seg_display', 0, '0', role: 'display', groups: [[0], [1], [2], [3], [4]]), board), '20');
    });

    test('a lista explícita é gravada e lida de volta', () {
      final map = peripheralMap([
        _inst('HEX', 'seg_display', 0x80005000, '16', role: 'display', groups: [[0, 1, 2, 3], [4, 5]]),
      ]);
      final text = emitLines(map, 2).join('\n');
      expect(text, contains('groups:'));
      final back = instancesOf({'peripherals': peripheralsOf(YamlText('peripherals:\n$text\n').parse())}).first;
      expect(back.groups, [[0, 1, 2, 3], [4, 5]]);
    });
  });
}

void singleKindTest() {
  test('CLINT e PLIC só podem ter uma instância', () {
    final a = PeripheralInstance(name: 'CLINT0', kind: 'clint', address: 0x2000000, size: '64K');
    final b = PeripheralInstance(name: 'CLINT1', kind: 'clint', address: 0x2010000, size: '64K');
    final p = checkPeripherals([a, b], 32, const []);
    expect(p.containsKey('CLINT0'), isFalse);
    expect(p['CLINT1'], contains('um CLINT'));
  });
  test('UART JTAG só pode ter uma instância', () {
    final a = PeripheralInstance(name: 'UART0', kind: 'uart_jtag', address: 0x80000000, size: '16');
    final b = PeripheralInstance(name: 'UART1', kind: 'uart_jtag', address: 0x80000010, size: '16');
    final p = checkPeripherals([a, b], 32, const []);
    expect(p.containsKey('UART0'), isFalse);
    expect(p['UART1'], contains('UART · JTAG'));
  });
}

void pinConflictTest() {
  test('seg_display e gpio de display no mesmo pino conflitam', () {
    final board = BoardInfo('x', '', '', {'display': 'HEX[0:1][6:0]'}, [], []);
    final a = PeripheralInstance(name: 'SEG', kind: 'seg_display', address: 0, size: '16', role: 'display', groups: 'all');
    final b = PeripheralInstance(name: 'D', kind: 'gpio', address: 0x40, size: '64', role: 'display', groups: 'all');
    expect(pinConflicts([a, b], board).keys, ['D']);
  });
}

void serialPinsTest() {
  test('TX só em pino bidirecional; RX também em pino só de entrada', () {
    final board = BoardInfo('x', '', '', {}, [], [
      (name: 'GPIO_0[0]', pin: 'A1', confirmed: 'manual'),
      (name: 'GPIO_0_IN[0]', pin: 'A2', confirmed: 'manual'),
      (name: 'ARDUINO_RESET_N', pin: 'A3', confirmed: 'manual'),
      (name: 'LEDR[0]', pin: 'A4', confirmed: 'manual'),
    ], directions: {'GPIO_0[0]': 'inout', 'GPIO_0_IN[0]': 'in'});
    expect([for (final p in serialPins(board, tx: true)) p.name], ['GPIO_0[0]']);
    expect([for (final p in serialPins(board, tx: false)) p.name], ['GPIO_0[0]', 'GPIO_0_IN[0]']);
  });
}

void reservedAndSuggestedTest() {
  test('pinos reservados saem da lista e o par do Arduino é sugerido', () {
    final board = BoardInfo('x', '', '', {}, [], [
      (name: 'GPIO_0[0]', pin: 'A1', confirmed: 'manual'),
      (name: 'GPIO_0[2]', pin: 'A2', confirmed: 'manual'),
      (name: 'ARDUINO_IO[0]', pin: 'A3', confirmed: 'manual'),
      (name: 'ARDUINO_IO[1]', pin: 'A4', confirmed: 'manual'),
    ], reserved: {'GPIO_0[2]'});
    expect([for (final p in serialPins(board, tx: true)) p.name], ['GPIO_0[0]', 'ARDUINO_IO[0]', 'ARDUINO_IO[1]']);
    expect(suggestedSerial(board), (tx: 'ARDUINO_IO[1]', rx: 'ARDUINO_IO[0]'));
  });
}

/// Os periféricos que o Tools 1.38 acrescentou: UART externa, áudio do HDMI e
/// o modo da Ethernet.
void tools138Tests() {
  test('a UART externa grava kind: uart sem tocar o console', () {
    final map = peripheralMap([
      PeripheralInstance(name: 'UART', kind: 'uart_pins', address: 0xC0000000, size: '1K'),
      PeripheralInstance(
          name: 'UART1', kind: 'uart_serial', address: 0xC0001000, size: '16', extra: externalExtra('uart_serial', const {})),
    ]);
    expect(map['UART'], isNot(contains('kind')));
    expect(map['UART1']['kind'], 'uart');
    expect(map['UART1'], isNot(contains('size')));
    expect(map['UART1']['has_flow_control'], false);
  });

  test('uma entrada kind: uart de outro nome volta como a UART externa', () {
    final doc = {
      'console': 'pinos',
      'peripherals': {
        'UART': {'base': 0xC0000000, 'size': 1024},
        'UART1': {'kind': 'uart', 'base': 0xC0001000, 'has_flow_control': true},
      },
    };
    final list = instancesOf(doc);
    expect(list.map((i) => i.kind), ['uart_pins', 'uart_serial']);
    expect(list[1].extra['has_flow_control'], true);
    expect(list[1].size, '16');
    expect(nextName('uart_serial', null, ['UART']), 'UART_SERIAL0');
  });

  test('o áudio do HDMI e o modo da Ethernet', () {
    expect(externalOf('hdmi_audio')!.bytesOf(null), 64);
    final eth = externalOf('eth')!;
    expect(eth.variantField, 'mode');
    expect(eth.defaultVariant, 'mii');
    expect(externalExtra('eth', const {'mode': 'rgmii'})['mode'], 'rgmii');
    expect(peripheralMap([
      PeripheralInstance(name: 'ETH0', kind: 'eth', address: 0xA0000000, size: '256', extra: externalExtra('eth', const {})),
    ])['ETH0']['mode'], 'mii');
  });

  test('todo kind do Tools 1.39 que o app conhece está na lista dos externos', () {
    const tools = {'ps2', 'video', 'sd_spi', 'sd_native', 'ir', 'lcd', 'usb', 'i2c', 'audio', 'eth', 'hdmi', 'hdmi_audio', 'tv', 'adc', 'spi', 'adxl345'};
    final app = {for (final s in externalSpecs) s.yamlKind};
    expect(app.containsAll(tools), isTrue);
    expect(app, contains('uart'));
    expect(app.containsAll({'hdmi_tmds', 'wifi', 'mipi'}), isTrue, reason: 'o Tools 1.39 aceita o hdmi_tmds e traz o wifi e o mipi');
    expect(externalOf('hdmi_tmds')!.bytesOf(null), 256 * 1024);
    expect(externalOf('wifi')!.bytesOf(null), 128);
    expect(externalOf('mipi')!.bytesOf(null), 64);
  });
}
