import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/memory_model.dart';
import 'package:platform_app/src/yaml_text.dart';

Map<String, dynamic> _fixture() => YamlText(File('test/fixtures/de0-cv.platform.yaml').readAsStringSync()).parse();

void main() {
  bootZifenceiTest();
  compactMapTest();
  overlapFixTest();
  legacyTests();
  reservedTests();
  banksTests();
  bootSizeTests();
  sideRulesTests();
  defaultDocTests();
  test('evalBytes entende as expressões do platform.yaml', () {
    expect(evalBytes('4K'), 4096);
    expect(evalBytes('1M-4K'), 1048576 - 4096);
    expect(evalBytes('1K+8'), 1032);
    expect(evalBytes(32), 32);
    expect(evalBytes('0x1000'), 4096);
    expect(evalBytes('abc'), isNull);
    expect(evalBytes(''), isNull);
  });

  test('sizeText', () {
    expect(sizeText(4096), '4K');
    expect(sizeText(1 << 20), '1M');
    expect(sizeText(100), '100');
  });

  test('janela do periférico: potência de 2, no mínimo 16 bytes', () {
    expect(windowBytes(4), 16);
    expect(windowBytes(16), 16);
    expect(windowBytes(17), 32);
    expect(windowBytes(64 * 1024), 64 * 1024);
    expect(windowBytes(4 << 20), 4 << 20);
  });

  test('o molde da DE0-CV no formato novo', () {
    final m = MemoryModel.fromPlatform(_fixture());
    expect(m.bootBytes, 4096);
    expect(m.rom, '252K');
    expect(m.ram, '64M');
    expect(m.icacheOn, isTrue);
    expect(m.icacheBits, 32768);
    expect(m.dcacheOn, isTrue);
    expect(m.addressBits, 32);
    // O PLIC termina em 0xF0400000, então o mapa pede 32 bits.
    expect(m.requiredBits, 32);
    expect(m.core['type'], 32);
  });

  test('cache é a presença da chave cache no segmento', () {
    final doc = _fixture();
    ((doc['memory'] as Map)['data'] as List).first.remove('cache');
    final m = MemoryModel.fromPlatform(doc);
    expect(m.icacheOn, isTrue);
    expect(m.dcacheOn, isFalse);
  });

  test('checkAddressBits: ADDR_BITS <= XLEN, o mínimo do mapa e AccessFaults', () {
    expect(MemoryModel.checkAddressBits(16, needed: 31, xlen: 32), contains('pelo menos'));
    expect(MemoryModel.checkAddressBits(40, needed: 31, xlen: 32), contains('XLEN'));
    expect(MemoryModel.checkAddressBits(40, needed: 31, xlen: 64), isNull);
    expect(MemoryModel.checkAddressBits(null, needed: 16, xlen: 32), isNotNull);
    expect(MemoryModel.checkAddressBits(70, needed: 16, xlen: 64), contains('16 a 64'));
    expect(MemoryModel.checkAddressBits(33, needed: 16, xlen: 32), contains('(32 bits)'));
    // Abaixo do XLEN, o Tools exige AccessFaults (V-A5).
    expect(MemoryModel.checkAddressBits(32, needed: 16, xlen: 32, accessFaults: false), isNull);
    expect(MemoryModel.checkAddressBits(24, needed: 16, xlen: 32, accessFaults: false), contains('AccessFaults'));
    expect(MemoryModel.checkAddressBits(24, needed: 16, xlen: 32, accessFaults: true), isNull);
  });

  /// O plano de [doc] com a memória de inicialização de [bytes].
  MemoryPlan withBoot(Map<String, dynamic> doc, int bytes) {
    final draft = MemoryDraft.fromDoc(doc)..setBootBytes(bytes);
    return planMemory(doc, memory: draft.toMemory());
  }

  test('crescer a BOOT_MEMORY move a memória de instruções, a entrada e os bancos', () {
    final plan = withBoot(_fixture(), 8192);
    expect(plan.error, isNull);
    final memory = plan.memory;
    expect((memory['boot'] as Map)['size'], '8K');
    expect(((memory['instructions'] as List).first as Map)['base'], 8192);
    expect(plan.entry, 8192);
    final banks = (plan.flash!['banks'] as List).cast<Map>();
    expect(banks.first['base'], 0x2000);
    expect(banks.last['base'], 0x21000);
  });

  test('boot que não é múltiplo de 4K recusa com bancos de FLASH', () {
    expect(withBoot(_fixture(), 2048).error, contains('4K'));
  });

  test('instruções que passam dos dados são recusadas', () {
    final doc = {
      'memory': {
        'boot': {'base': 0, 'size': '4K'},
        'instructions': [
          {'type': 'onchip', 'base': 0x1000, 'size': '28K'}
        ],
        'data': [
          {'type': 'onchip', 'base': 0x8000, 'size': '32K'}
        ],
      },
      'boot': {'entry': 0x1000},
    };
    expect(withBoot(doc, 8192).error, contains('passa do início de Memória de Dados'));
    expect(planMemory(doc).error, isNull);
    final draft = MemoryDraft.fromDoc(doc)..instructions.first.size = 'xyz';
    expect(planMemory(doc, memory: draft.toMemory()).error, contains('tamanho inválido'));
  });

  group('segmentos internos e externos', () {
    SegmentDraft seg({String type = 'onchip', bool onBus = false, int? cache, String size = '4K'}) =>
        SegmentDraft(type: type, onBus: onBus, base: 0x1000, size: size, cacheBits: cache);

    test('interna é onchip na porta direta; externa vai pelo barramento', () {
      final internal = SegmentDraft.fromMap({'type': 'onchip', 'base': 0, 'size': '4K', 'on_bus': false});
      expect(internal.onBus, isFalse);
      // Sem on_bus, só o onchip é interno.
      expect(SegmentDraft.fromMap({'type': 'sdram', 'base': 0, 'size': '1M'}).onBus, isTrue);
      expect(SegmentDraft.fromMap({'type': 'onchip', 'base': 0, 'size': '1M'}).onBus, isFalse);
    });

    test('um tipo que não é onchip exige o barramento', () {
      expect(segmentProblem(seg(type: 'sdram', onBus: false), 'M'), contains('só existe no barramento'));
      expect(segmentProblem(seg(type: 'sdram', onBus: true), 'M'), isNull);
      expect(segmentProblem(seg(type: 'onchip', onBus: true), 'M'), isNull);
    });

    test('a cache só existe sobre memória externa e é potência de 2 de ao menos 256', () {
      expect(segmentProblem(seg(cache: 4096), 'M'), contains('só existe sobre memória externa'));
      expect(segmentProblem(seg(onBus: true, cache: 4096), 'M'), isNull);
      expect(segmentProblem(seg(onBus: true, cache: 1000), 'M'), contains('potência de 2'));
      expect(segmentProblem(seg(onBus: true, cache: 128), 'M'), contains('256'));
    });

    test('a memória emulada tem latência e setor', () {
      final e = seg(type: 'emulated', onBus: true)
        ..latencyFirst = 24
        ..latencyNext = 4
        ..sectorBytes = 4096;
      expect(segmentProblem(e, 'M'), isNull);
      expect(e.toMap()['latency'], {'first': 24, 'next': 4});
      expect(e.toMap()['sector_bytes'], 4096);
      e.latencyNext = 0;
      expect(segmentProblem(e, 'M'), contains('latência'));
      // Fora da emulada, a latência não é gravada.
      expect(seg(type: 'sdram', onBus: true).toMap().containsKey('latency'), isFalse);
    });

    test('on_bus vai em todos os segmentos e a cache só quando existe', () {
      expect(seg().toMap()['on_bus'], isFalse);
      expect(seg().toMap().containsKey('cache'), isFalse);
      expect(seg(onBus: true, cache: 4096).toMap()['cache'], {'size_bits': 4096});
    });

    test('as chaves que o app não conhece são preservadas', () {
      final s = SegmentDraft.fromMap({'type': 'onchip', 'base': 0, 'size': '4K', 'futuro': 'x'});
      expect(s.toMap()['futuro'], 'x');
    });
  });

  group('mais de um segmento por lado', () {
    test('dois segmentos de dados externos, sem sobreposição', () {
      final doc = _fixture();
      final draft = MemoryDraft.fromDoc(doc);
      draft.data.add(SegmentDraft(type: 'sram', onBus: true, base: draft.nextFreeBase(1 << 20), size: '1M'));
      final plan = planMemory(doc, memory: draft.toMemory());
      expect(plan.error, isNull);
      final names = segmentsOf(plan.memory).map((s) => s.name);
      expect(names, containsAll(['Memória de Dados 1', 'Memória de Dados 2']));
      expect(names, contains('Memória de Instruções'));
    });

    test('um segmento novo no mesmo lugar de outro é recusado', () {
      final doc = _fixture();
      final draft = MemoryDraft.fromDoc(doc);
      draft.data.add(draft.data.first.copy()..cacheBits = null);
      expect(planMemory(doc, memory: draft.toMemory()).error, contains('passa do início'));
    });

    test('dois flashes externos de instruções', () {
      final doc = _fixture();
      final draft = MemoryDraft.fromDoc(doc);
      draft.instructions.add(SegmentDraft(type: 'flash', onBus: true, base: 0x10000000, size: '1M'));
      expect(planMemory(doc, memory: draft.toMemory()).error, isNull);
    });

    test('cada lado precisa de pelo menos um segmento', () {
      final doc = _fixture();
      final draft = MemoryDraft.fromDoc(doc)..data.clear();
      expect(planMemory(doc, memory: draft.toMemory()).error, contains('Memória de Dados'));
    });

    test('o próximo endereço livre vem depois de tudo e alinhado', () {
      final draft = MemoryDraft.fromDoc(_fixture());
      final next = draft.nextFreeBase(1 << 20);
      expect(next % (1 << 20), 0);
      for (final s in segmentsOf(draft.toMemory())) {
        expect(next >= s.base + s.bytes, isTrue);
      }
    });

    test('o molde e o rascunho dão o mesmo bloco memory', () {
      final doc = _fixture();
      final back = MemoryDraft.fromDoc(doc).toMemory();
      final original = doc['memory'] as Map;
      expect(((back['instructions'] as List).first as Map)['type'], 'emulated');
      expect((((back['instructions'] as List).first as Map)['latency'] as Map)['first'], 24);
      expect((((back['data'] as List).first as Map)['cache'] as Map)['size_bits'], 32768);
      expect((original['boot'] as Map)['size'], (back['boot'] as Map)['size']);
    });
  });

  test('o mínimo de bits vem do fim do mapa e das janelas', () {
    expect(requiredAddressBits({
      'memory': {
        'boot': {'base': 0, 'size': '64K'},
      },
    }), 16);
    expect(requiredAddressBits({
      'memory': {
        'boot': {'base': 0x80000000, 'size': '4K'},
      },
    }), 32);
    expect(requiredAddressBits({
      'memory': {'boot': {'base': 0, 'size': '4K'}},
      'peripherals': {'UART': {'base': 0xC00000, 'size': 16}},
    }), 24);
  });

  test('aplicar boot 8K, entrada e address_bits no platform.yaml do PR', () {
    final yaml = YamlText(File('test/fixtures/de0-cv.platform.yaml').readAsStringSync());
    final doc = yaml.parse();
    final plan = planMemory(doc, memory: (MemoryDraft.fromDoc(doc)..setBootBytes(8192)).toMemory());
    applyPlan(yaml, doc, plan);
    yaml.setOrAppendTop('address_bits', '32');
    final after = yaml.parse();
    final memory = after['memory'] as Map;
    expect((memory['boot'] as Map)['size'], '8K');
    expect(((memory['instructions'] as List).first as Map)['base'], 0x2000);
    expect((after['boot'] as Map)['entry'], 0x2000);
    final banks = ((after['flash'] as Map)['banks'] as List).cast<Map>();
    expect(banks.first['base'], 0x2000, reason: 'o banco A anda junto com a FLASH');
    expect(after['address_bits'], 32);
    // O resto do arquivo não muda.
    expect(after['peripherals'], doc['peripherals']);
    expect(after['reserved'], doc['reserved']);
    expect(after['clocks'], doc['clocks']);
    expect(after['core'], doc['core']);
    final out = Platform.environment['EDIT_OUT'];
    if (out != null) File(out).writeAsStringSync(yaml.text);
  });

  test('tamanho de cache aceita K e M', () {
    expect(parseCacheBits('4096'), 4096);
    expect(parseCacheBits('4K'), 4096);
    expect(parseCacheBits(' 32K '), 32768);
    expect(parseCacheBits('1M'), 1 << 20);
    expect(parseCacheBits('0'), isNull);
    expect(parseCacheBits('abc'), isNull);
    expect(parseCacheBits(''), isNull);
  });
}

void legacyTests() {
  test('molde no formato antigo é reconhecido e o novo não', () {
    expect(isNewFormat(_fixture()), isTrue);
    expect(isNewFormat({'profile': 'rv32i', 'regions': <Object>[]}), isFalse);
    expect(isNewFormat({'core': {'type': 32}, 'memory': {'boot': {'base': 0}}}), isTrue);
  });
}

void defaultDocTests() {
  test('o molde padrão é um molde válido do formato novo', () {
    final doc = defaultPlatformDoc();
    expect(isNewFormat(doc), isTrue);
    final m = MemoryModel.fromPlatform(doc);
    expect(m.bootBytes, 4096);
    expect(m.rom, '28K');
    expect(m.ram, '32K');
    expect(m.icacheOn, isFalse);
    expect(m.requiredBits, 16);
    expect(planMemory(doc).error, isNull);
    expect(planMemory(doc, memory: (MemoryDraft.fromDoc(doc)..setBootBytes(8192)).toMemory()).error, contains('Memória de Dados'), reason: '28K a partir de 8K passa do início dos dados');
  });
}

void reservedTests() {
  test('as palavras reservadas acompanham o fim da memória de dados', () {
    final doc = _fixture();
    final draft = MemoryDraft.fromDoc(doc);
    draft.data.first.size = '1M';
    final plan = planMemory(doc, memory: draft.toMemory());
    expect(plan.error, isNull);
    final r = plan.reserved!;
    // A distância até o fim se mantém: stdout 0x420 antes, tohost 0x18, fromhost 0x10.
    const end = 0x40000000 + (1 << 20);
    expect((r['stdout'] as Map)['base'], end - 0x420);
    expect((r['tohost'] as Map)['base'], end - 0x18);
    expect((r['fromhost'] as Map)['base'], end - 0x10);
    expect((r['stdout'] as Map)['size'], '1K+8');
  });

  test('sem mudar o fim da memória de dados, as palavras ficam onde estão', () {
    final doc = _fixture();
    expect(planMemory(doc, memory: MemoryDraft.fromDoc(doc).toMemory()).reserved, isNull);
  });

  test('memória de dados pequena demais para as palavras reservadas', () {
    final doc = _fixture();
    final draft = MemoryDraft.fromDoc(doc);
    draft.data.first.size = '256';
    expect(planMemory(doc, memory: draft.toMemory()).error, contains('pequena demais'));
  });

  test('aplicar grava as palavras reservadas no novo lugar', () {
    final yaml = YamlText(File('test/fixtures/de0-cv.platform.yaml').readAsStringSync());
    final doc = yaml.parse();
    final draft = MemoryDraft.fromDoc(doc);
    draft.data.first.size = '1M';
    applyPlan(yaml, doc, planMemory(doc, memory: draft.toMemory()));
    final after = yaml.parse();
    expect(((after['reserved'] as Map)['fromhost'] as Map)['base'], 0x40000000 + (1 << 20) - 0x10);
    expect(((after['memory'] as Map)['data'] as List).first['size'], '1M');
  });
}

void banksTests() {
  test('mudar o tamanho da memória de instruções refaz os bancos da FLASH', () {
    final doc = _fixture();
    final draft = MemoryDraft.fromDoc(doc);
    draft.instructions.first.size = '28K';
    final plan = planMemory(doc, memory: draft.toMemory());
    expect(plan.error, isNull);
    final banks = (plan.flash!['banks'] as List).cast<Map>();
    // 28K em setores de 4K são 7 setores: o A fica com 4 (16K) e o B com 3 (12K).
    expect(banks[0], {'name': 'A', 'base': 0x1000, 'size': '16K'});
    expect(banks[1], {'name': 'B', 'base': 0x5000, 'size': '12K'});
  });

  test('o tamanho original mantém os bancos como no molde (A 124K e B 128K)', () {
    final doc = _fixture();
    final plan = planMemory(doc, memory: MemoryDraft.fromDoc(doc).toMemory());
    // Sem mudança nenhuma, não há o que refazer.
    expect(plan.flash!['banks'], doc['flash']['banks']);
  });

  test('o setor da FLASH emulada manda no tamanho dos bancos', () {
    final doc = _fixture();
    final draft = MemoryDraft.fromDoc(doc);
    draft.instructions.first
      ..size = '64K'
      ..sectorBytes = 8192;
    final banks = (planMemory(doc, memory: draft.toMemory()).flash!['banks'] as List).cast<Map>();
    expect(banks[0]['size'], '32K');
    expect(banks[1]['size'], '32K');
  });
}

void bootSizeTests() {
  test('o tamanho da memória de inicialização pode ser escrito à mão, até abaixo de 1K', () {
    for (final ok in ['512', '256', '1K', '4K', '64K', '16', '0x200']) {
      expect(bootSizeProblem(ok), isNull, reason: ok);
    }
    expect(bootSizeProblem('abc'), contains('Escreva'));
    expect(bootSizeProblem(''), contains('Escreva'));
    expect(bootSizeProblem('3K'), contains('potência de 2'));
    expect(bootSizeProblem('500'), contains('potência de 2'));
    expect(bootSizeProblem('8'), contains('16 bytes'));
    expect(bootSizeProblem('0'), contains('16 bytes'));
  });

  test('uma memória de inicialização de 512 bytes move a de instruções', () {
    final doc = defaultPlatformDoc();
    final draft = MemoryDraft.fromDoc(doc)..setBootBytes(512);
    final plan = planMemory(doc, memory: draft.toMemory());
    expect(plan.error, isNull);
    expect((plan.memory['boot'] as Map)['size'], '512');
    expect(((plan.memory['instructions'] as List).first as Map)['base'], 512);
    expect(plan.entry, 512);
  });

  test('o plano recusa um tamanho de inicialização que não é potência de 2', () {
    final doc = defaultPlatformDoc();
    final memory = MemoryDraft.fromDoc(doc).toMemory();
    (memory['boot'] as Map)['size'] = '3K';
    expect(planMemory(doc, memory: memory).error, contains('potência de 2'));
  });

  test('com bancos de FLASH, um boot que desalinha o setor de 4K é recusado', () {
    final doc = _fixture();
    final draft = MemoryDraft.fromDoc(doc)..setBootBytes(512);
    expect(planMemory(doc, memory: draft.toMemory()).error, contains('4K'));
  });
}

void sideRulesTests() {
  MemoryPlan plan(void Function(MemoryDraft d) edit) {
    final doc = _fixture();
    final d = MemoryDraft.fromDoc(doc);
    edit(d);
    return planMemory(doc, memory: d.toMemory());
  }

  test('um lado só pode ter uma memória interna', () {
    final p = plan((d) {
      d.data.first
        ..onBus = false
        ..type = 'onchip'
        ..cacheBits = null;
      d.data.add(SegmentDraft(type: 'onchip', onBus: false, base: d.nextFreeBase(1 << 20), size: '1M'));
    });
    expect(p.error, contains('só pode ter uma memória interna'));
  });

  test('uma interna e uma externa no mesmo lado valem', () {
    final p = plan((d) {
      d.data.first
        ..onBus = false
        ..type = 'onchip'
        ..cacheBits = null;
      d.data.add(SegmentDraft(type: 'sdram', onBus: true, base: d.nextFreeBase(1 << 20), size: '1M'));
    });
    expect(p.error, isNull);
  });

  test('um lado só pode ter uma cache', () {
    final p = plan((d) {
      d.data.add(SegmentDraft(type: 'sram', onBus: true, base: d.nextFreeBase(1 << 20), size: '1M', cacheBits: 4096));
    });
    expect(p.error, contains('só pode ter uma cache'));
  });

  test('cada lado conta a sua cache: uma nas instruções e uma nos dados valem', () {
    expect(plan((d) {}).error, isNull);
  });

  test('FLASH não vale na memória de dados, mas vale nas instruções', () {
    expect(plan((d) {
      d.data.first.type = 'flash';
    }).error, contains('só existe na memória de instruções'));
    expect(plan((d) {
      d.instructions.first.type = 'flash';
    }).error, isNull);
  });
}

void overlapFixTest() {
  test('sugere o fim das instruções como base da memória de dados', () {
    final d = MemoryDraft(
      bootBase: 0,
      bootBytes: 4096,
      instructions: [SegmentDraft(type: 'onchip', onBus: false, base: 0x1000, size: '64K')],
      data: [SegmentDraft(type: 'onchip', onBus: false, base: 0x8000, size: '32K')],
    );
    final fix = d.overlapFix();
    expect(fix, isNotNull);
    expect(fix!.base, 0x11000);
    fix.segment.base = fix.base;
    expect(d.overlapFix(), isNull);
  });
}

void compactMapTest() {
  test('o menor addr_t separa memória (baixo) de periféricos (alto)', () {
    final m = compactAddressMap(0x11000, [0x40, 0x10000]);
    // memória até 0x11000 pede metade de 128K; periféricos de 64K+64 cabem nela.
    expect(m.bits, 18);
    expect(m.bases[1], 0x20000);
    expect(m.bases[0], 0x30000);
  });
}

void bootZifenceiTest() {
  test('o boot da plataforma de partida pede Zifencei mesmo no formato antigo', () {
    final dir = Directory.systemTemp.createTempSync('boot_zifencei');
    addTearDown(() => dir.deleteSync(recursive: true));
    final plat = Directory('${dir.path}/src/cyclone-v/x/runtime')..createSync(recursive: true);
    File('${dir.path}/src/cyclone-v/x/platform.yaml').writeAsStringSync('boards: [de0-cv]\ntop: x\nprofile: rv32im\n');
    File('${plat.path}/boot_memory.S').writeAsStringSync('  fence.i\n');
    expect(MemoryModel.bootNeedsZifencei(dir.path, 'de0-cv'), isTrue);
    expect(MemoryModel.bootNeedsZifencei(dir.path, 'de10-lite'), isFalse);
  });
}
