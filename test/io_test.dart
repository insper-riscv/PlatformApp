import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/tools.dart';

void main() {
  memoriesTests();
  test('conta os itens dos sinais', () {
    expect(signalCount('LEDR[9:0]'), 10);
    expect(signalCount('KEY[3:0]'), 4);
    expect(signalCount('HEX[5:0][6:0]'), 6);
    expect(signalCount('CLOCK_50'), 1);
  });

  test('resumo da E/S com quantidades', () {
    expect(
      describeIo({'leds': 'LEDR[9:0]', 'switches': 'SW[9:0]', 'keys': 'KEY[3:0]', 'display': 'HEX[5:0][6:0]'}),
      '10 LEDs, 10 chaves, 4 botões, 6 displays de 7 segmentos',
    );
    expect(describeIo({'leds': 'LED[0:0]'}), '1 LED');
    expect(describeIo({}), contains('sem'));
  });

  test('a DE0-CV real do cache', () {
    final repo = '${Platform.environment['HOME']}/.insper-cache/Insper-RISC-V';
    final info = BoardInfo.read(repo, 'de0-cv');
    if (info == null) return;
    expect(describeIo(info.io), startsWith('10 LEDs, 10 chaves, 4 botões, 6 displays de 7 segmentos'));
  });
}

void memoriesTests() {
  test('as memórias de cada placa vêm do board.yaml', () {
    final repo = '${Platform.environment['HOME']}/.insper-cache/Insper-RISC-V';
    final de0 = BoardInfo.read(repo, 'de0-cv');
    final de2 = BoardInfo.read(repo, 'de2-115');
    final nano = BoardInfo.read(repo, 'de0-nano');
    if (de0 == null || de2 == null || nano == null) return;
    expect(de0.memories, {'sdram'});
    expect(de2.memories, {'sdram', 'sram', 'nor'});
    expect(nano.memories, {'sdram', 'serial_flash'});
  });
}
