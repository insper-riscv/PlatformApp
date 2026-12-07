import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'memory_types.dart';
import 'tools/models.dart';

/// Tipo de uma ligação do diagrama: decide a cor.
enum LinkKind { data, control, stall, redirect }

/// Uma caixa. [ext] é a extensão que a adicionou (null = base); [badges] são
/// as extensões que não a criaram mas mudaram o que ela faz.
class DBox {
  DBox(
    this.rect,
    this.label, {
    this.sub,
    this.ext,
    this.badges = const [],
    this.tone = BoxTone.block,
    this.dashed = false,
  });
  final Rect rect;
  final String label;
  final String? sub;
  final String? ext;
  final List<String> badges;
  final BoxTone tone;
  final bool dashed;
}

enum BoxTone { container, block, memory, peripheral, bus }

class DLine {
  DLine(this.a, this.b, this.kind, {this.arrow = true, this.ext});
  final Offset a;
  final Offset b;
  final LinkKind kind;
  final bool arrow;
  final String? ext;
}

class DLabel {
  DLabel(this.at, this.text, {this.vertical = false, this.small = false});
  final Offset at;
  final String text;
  final bool vertical;
  final bool small;
}

/// O que uma extensão traz ao núcleo, para a legenda.
class ExtEffect {
  const ExtEffect(this.adds, this.changes);
  final List<String> adds;
  final List<String> changes;
}

class Diagram {
  Diagram(
    this.size,
    this.boxes,
    this.lines,
    this.labels, [
    this.active = const [],
  ]);
  final Size size;
  final List<DBox> boxes;
  final List<DLine> lines;
  final List<DLabel> labels;

  /// Extensões ligadas, na ordem da legenda.
  final List<String> active;
}

/// O que cada extensão adiciona ou muda no pipeline (fonte: docs do Core).
const Map<String, ExtEffect> extensionEffects = {
  'M': ExtEffect(
    [
      'ID: m_decode',
      'EX: multdiv (multiplicador de Booth + divisor), registrador de fusão de pares',
      'Stall: muldiv_stall (33 a 37 ciclos; 3 se fundir par)',
    ],
    [
      'Controle: is_muldiv',
      'EX: o resultado do multdiv entra no mux de resultado',
    ],
  ),
  'Zmmul': ExtEffect(
    [
      'ID: m_decode (só MUL, MULH, MULHSU, MULHU)',
      'EX: multdiv só com o multiplicador',
      'Stall: muldiv_stall (33 ciclos)',
    ],
    ['Controle: is_muldiv', 'DIV e REM viram instrução ilegal'],
  ),
  'Zicsr': ExtEffect(
    [
      'ID: csr_decode',
      'EX: csr_file e trap_unit',
      'Redirecionamento: trap e MRET para mtvec e mepc',
    ],
    [
      'Controle: is_csr e endereço do CSR no imediato',
      'EX: o resultado do CSR entra no mux de resultado',
      'Desvio com alvo desalinhado passa a gerar exceção',
    ],
  ),
  'Zicntr': ExtEffect(
    ['csr_file: mcycle, minstret e time (64 bits)'],
    ['Os endereços dos contadores deixam de ser ilegais'],
  ),
  'Zihpm': ExtEffect(
    ['csr_file: contadores de eventos (hpm_counter_bank)'],
    ['Os endereços mhpmcounter e mhpmevent deixam de ser ilegais'],
  ),
  'Sscofpmf': ExtEffect(
    ['csr_file: bit de estouro e filtragem por modo nos contadores'],
    ['Interrupção de estouro de contador'],
  ),
  'Zifencei': ExtEffect([
    'EX: fencei_unit',
    'Stall: fencei_busy (espera o flush da cache de dados)',
    'Redirecionamento: FENCE.I volta ao PC+4 e invalida a cache de instruções',
  ], []),
  'Zicond': ExtEffect(
    ['ID: zicond_decode', 'EX: zicond_unit (czero.eqz, czero.nez)'],
    [
      'Código de operação de 5 bits no campo da ULA; o resultado entra no mux de resultado',
    ],
  ),
  'Zimop': ExtEffect(
    ['ID: zimop_decode (mop.r.n e mop.rr.n)'],
    [
      'A instrução vira escrita de zero em rd e nunca altera o fluxo de controle',
    ],
  ),
  'Zihintpause': ExtEffect(
    ['ID: zihintpause_decode'],
    ['pause deixa de escrever em rd (continua sendo um nop)'],
  ),
  'Zihintntl': ExtEffect(
    ['ID: zihintntl_decode'],
    ['As quatro dicas deixam de escrever em rd (continuam sendo nop)'],
  ),
  'Zicclsm': ExtEffect(
    ['MEM: acesso desalinhado'],
    ['Stall: um ciclo extra quando o acesso cruza a palavra na RAM interna'],
  ),
  'AccessFaults': ExtEffect(
    ['MEM: trap_unit de acesso (exceção de load e store)'],
    ['Redirecionamento: a exceção de MEM tem prioridade sobre as de EX'],
  ),
  'E': ExtEffect([], [
    'ID: banco de registradores com 16 registradores (x0 a x15)',
    'ID: x16 a x31 viram instrução ilegal',
  ]),
};

/// As extensões de [names] mais as que a matriz do núcleo diz que elas
/// incluem ([implies], do `describe`), numa ordem fixa (a da legenda).
List<String> effectiveExtensions(
  Iterable<String> names, {
  bool baseE = false,
  Map<String, List<String>> implies = const {},
}) {
  final canon = {for (final e in extensionEffects.keys) e.toLowerCase(): e};
  final set = <String>{};
  final seen = <String>{};
  void add(String name) {
    final lower = name.toLowerCase();
    if (!seen.add(lower)) return;
    if (canon[lower] case final known?) set.add(known);
    for (final e in implies.entries) {
      if (e.key.toLowerCase() == lower) e.value.forEach(add);
    }
  }

  names.forEach(add);
  if (baseE) set.add('E');
  // Zmmul sai se M já a traz.
  if (set.contains('M')) set.remove('Zmmul');
  return [
    for (final e in extensionEffects.keys)
      if (set.contains(e)) e,
  ];
}

class _Chip {
  _Chip(this.stage, this.text, this.kind, {this.ext, this.up = false});
  final int stage;
  final String text;
  final LinkKind kind;
  final String? ext;

  /// A seta aponta para o estágio (true) ou parte dele (false).
  final bool up;
}

class _Blk {
  _Blk(this.label, {this.sub, this.ext, this.badges = const []});
  final String label;
  final String? sub;
  final String? ext;
  final List<String> badges;
}

/// O diagrama da CPU interna: os cinco estágios, os registradores de barreira
/// e os barramentos de controle, stall, redirecionamento e adiantamento. O que
/// as extensões ligadas adicionam ou mudam leva a cor da extensão.
Diagram buildCpuDiagram(
  Iterable<String> extensions, {
  bool baseE = false,
  Map<String, List<String>> implies = const {},
}) {
  final ex = effectiveExtensions(extensions, baseE: baseE, implies: implies);
  bool has(String e) => ex.contains(e);
  final hasMul = has('M') || has('Zmmul');

  final stages = <int, List<_Blk>>{
    0: [
      _Blk(
        'PC e mux do próximo PC',
        sub: 'PC+4 | desvio | JALR | redirecionamento',
      ),
      _Blk('Região de busca', sub: 'boot | flash | cache de instruções'),
    ],
    1: [
      _Blk('Unidade de controle'),
      _Blk('Extensor de imediato'),
      _Blk(
        'Banco de registradores',
        sub: has('E') ? 'x0 a x15' : 'x0 a x31',
        badges: [if (has('E')) 'E'],
      ),
      _Blk('HDU e bolha', sub: 'load-use'),
      _Blk('Casamento do adiantamento'),
      if (hasMul)
        _Blk(
          has('M') ? 'm_decode' : 'm_decode (só MUL*)',
          ext: has('M') ? 'M' : 'Zmmul',
        ),
      if (has('Zicsr')) _Blk('csr_decode', ext: 'Zicsr'),
      if (has('Zicond')) _Blk('zicond_decode', ext: 'Zicond'),
      if (has('Zimop')) _Blk('zimop_decode', ext: 'Zimop'),
      if (has('Zihintpause')) _Blk('zihintpause_decode', ext: 'Zihintpause'),
      if (has('Zihintntl')) _Blk('zihintntl_decode', ext: 'Zihintntl'),
    ],
    2: [
      _Blk('Adiantamento (forwarding)'),
      _Blk('ULA', sub: 'e somador de desvio'),
      _Blk('store_manager', sub: 'lanes e máscara de bytes'),
      if (hasMul)
        _Blk(
          has('M') ? 'multdiv' : 'multdiv (só multiplicador)',
          sub: has('M') ? 'Booth + divisor' : 'Booth',
          ext: has('M') ? 'M' : 'Zmmul',
        ),
      if (has('Zicsr'))
        _Blk(
          'csr_file',
          sub: 'CSRs',
          ext: 'Zicsr',
          badges: [
            if (has('Zicntr')) 'Zicntr',
            if (has('Zihpm')) 'Zihpm',
            if (has('Sscofpmf')) 'Sscofpmf',
          ],
        ),
      if (has('Zicsr'))
        _Blk('trap_unit', sub: 'exceções, ECALL, MRET', ext: 'Zicsr'),
      if (has('Zicond')) _Blk('zicond_unit', ext: 'Zicond'),
      if (has('Zifencei')) _Blk('fencei_unit', ext: 'Zifencei'),
    ],
    3: [
      _Blk('stage_mem', sub: 'flash | RAM | barramento externo'),
      if (has('AccessFaults'))
        _Blk('trap_unit (acesso)', sub: 'load e store', ext: 'AccessFaults'),
      if (has('Zicclsm'))
        _Blk(
          'acesso desalinhado',
          sub: 'dois acessos se cruza a palavra',
          ext: 'Zicclsm',
        ),
    ],
    4: [
      _Blk('extender_ram', sub: 'byte, meia-palavra, palavra'),
      _Blk('Mux de write-back', sub: 'ALU | memória'),
    ],
  };

  const titles = ['IF', 'ID', 'EX', 'MEM', 'WB'];
  const stageW = [160.0, 230.0, 270.0, 200.0, 170.0];
  const barrierW = 40.0;
  const left = 24.0;
  const top = 36.0;
  const boxH = 44.0;
  const gap = 8.0;
  final rows = stages.values.map((l) => l.length).reduce(math.max);
  final stageH = 40 + rows * (boxH + gap) + 8;

  final boxes = <DBox>[];
  final lines = <DLine>[];
  final labels = <DLabel>[];

  // Posições dos estágios e das barreiras.
  final stageX = <double>[];
  final barrierX = <double>[];
  var x = left;
  for (var i = 0; i < 5; i++) {
    stageX.add(x);
    x += stageW[i];
    if (i < 4) {
      barrierX.add(x + 8);
      x += barrierW + 16;
    }
  }
  final width = x + left;

  const barrierNames = ['IF/ID', 'ID/EX', 'EX/MEM', 'MEM/WB'];
  for (var i = 0; i < 5; i++) {
    boxes.add(
      DBox(
        Rect.fromLTWH(stageX[i], top, stageW[i], stageH),
        titles[i],
        tone: BoxTone.container,
      ),
    );
    var y = top + 40;
    for (final b in stages[i]!) {
      boxes.add(
        DBox(
          Rect.fromLTWH(stageX[i] + 10, y, stageW[i] - 20, boxH),
          b.label,
          sub: b.sub,
          ext: b.ext,
          badges: b.badges,
        ),
      );
      y += boxH + gap;
    }
  }
  for (var i = 0; i < 4; i++) {
    boxes.add(
      DBox(
        Rect.fromLTWH(barrierX[i], top, barrierW, stageH),
        barrierNames[i],
        tone: BoxTone.bus,
      ),
    );
    // Fluxo de dados: do estágio à barreira e da barreira ao estágio seguinte.
    final midY = top + 20;
    lines.add(
      DLine(
        Offset(stageX[i] + stageW[i], midY),
        Offset(barrierX[i], midY),
        LinkKind.data,
      ),
    );
    lines.add(
      DLine(
        Offset(barrierX[i] + barrierW, midY),
        Offset(stageX[i + 1], midY),
        LinkKind.data,
      ),
    );
  }

  // Faixas de barramento abaixo dos estágios.
  final chips = <String, List<_Chip>>{
    'Controle': [
      _Chip(1, 'alu_op, sel_*, wb_sel, we_reg', LinkKind.control),
      _Chip(2, 'branch, jump, alu_op', LinkKind.control, up: true),
      _Chip(3, 'en_ram, re_ram, we_ram', LinkKind.control, up: true),
      _Chip(4, 'ext_ram_op, wb_sel', LinkKind.control, up: true),
      if (hasMul)
        _Chip(1, 'is_muldiv', LinkKind.control, ext: has('M') ? 'M' : 'Zmmul'),
      if (has('Zicsr'))
        _Chip(1, 'is_csr, endereço do CSR', LinkKind.control, ext: 'Zicsr'),
      if (has('Zicond'))
        _Chip(1, 'código de 5 bits (czero)', LinkKind.control, ext: 'Zicond'),
      if (has('Zimop'))
        _Chip(1, 'we_reg, resultado 0', LinkKind.control, ext: 'Zimop'),
      if (has('Zihintpause') || has('Zihintntl'))
        _Chip(
          1,
          'dica: we_reg = 0',
          LinkKind.control,
          ext: has('Zihintpause') ? 'Zihintpause' : 'Zihintntl',
        ),
    ],
    'Stall': [
      _Chip(1, 'load-use: pc_we, ifid_we, bubble_sel', LinkKind.stall),
      _Chip(3, 'ext_wait (periférico ou SDRAM)', LinkKind.stall),
      if (hasMul)
        _Chip(2, 'muldiv_stall', LinkKind.stall, ext: has('M') ? 'M' : 'Zmmul'),
      if (has('Zifencei'))
        _Chip(2, 'fencei_busy', LinkKind.stall, ext: 'Zifencei'),
      if (has('Zicclsm'))
        _Chip(3, '+1 ciclo (cruza palavra)', LinkKind.stall, ext: 'Zicclsm'),
    ],
    'Redirecionamento': [
      _Chip(
        2,
        'desvio ou salto tomado: flush IF/ID e ID/EX',
        LinkKind.redirect,
      ),
      if (has('Zicsr'))
        _Chip(2, 'trap, MRET: mtvec, mepc', LinkKind.redirect, ext: 'Zicsr'),
      if (has('AccessFaults'))
        _Chip(
          3,
          'exceção de load/store',
          LinkKind.redirect,
          ext: 'AccessFaults',
        ),
      if (has('Zifencei'))
        _Chip(
          2,
          'FENCE.I: PC+4, invalida I-cache',
          LinkKind.redirect,
          ext: 'Zifencei',
        ),
    ],
    'Adiantamento': [
      _Chip(2, 'EX/MEM, MEM/WB, WB2 → operandos de EX', LinkKind.data),
      _Chip(4, 'wb_data → banco de registradores', LinkKind.data, up: true),
    ],
  };

  const laneTitles = {
    "Controle": "Barramento de controle (a unidade de controle de ID alimenta EX, MEM e WB)",
    "Stall": "Barramento de stall (congela o PC e o IF/ID; as barreiras seguintes seguram o que já avançou)",
    "Redirecionamento": "Barramento de redirecionamento (escolhe o próximo PC e descarta o que foi buscado)",
    "Adiantamento": "Barramento de adiantamento e write-back (dados de volta a EX e ao banco de registradores)",
  };
  var laneY = top + stageH + 28;
  const chipH = 22.0;
  for (final entry in chips.entries) {
    final perStage = <int, int>{};
    for (final c in entry.value) {
      perStage[c.stage] = (perStage[c.stage] ?? 0) + 1;
    }
    final laneRows = perStage.values.reduce(math.max);
    final laneH = laneRows * (chipH + 4) + 8;
    boxes.add(
      DBox(
        Rect.fromLTWH(left, laneY, width - 2 * left, laneH),
        '',
        tone: BoxTone.bus,
        dashed: true,
      ),
    );
    labels.add(
      DLabel(
        Offset(left + 4, laneY - 14),
        laneTitles[entry.key] ?? entry.key,
        small: true,
      ),
    );
    final used = <int, int>{};
    for (final c in entry.value) {
      final n = used[c.stage] = (used[c.stage] ?? 0) + 1;
      final inStage = perStage[c.stage]!;
      final cy = laneY + 4 + (n - 1) * (chipH + 4);
      // As ligações descem à esquerda das caixas: a de cada caixa passa por
      // fora das que estão acima dela.
      final lineX = stageX[c.stage] + 8 + (n - 1) * 6;
      final cx = stageX[c.stage] + 12 + inStage * 6;
      final cw = stageX[c.stage] + stageW[c.stage] - 6 - cx;
      boxes.add(
        DBox(
          Rect.fromLTWH(cx, cy, cw, chipH),
          c.text,
          ext: c.ext,
          tone: BoxTone.bus,
        ),
      );
      final consumer = c.up || entry.key == 'Controle' && c.stage > 1;
      final stageEnd = Offset(lineX, top + stageH);
      final chipEnd = Offset(lineX, cy + chipH / 2);
      lines.add(
        consumer
            ? DLine(chipEnd, stageEnd, c.kind, ext: c.ext)
            : DLine(stageEnd, chipEnd, c.kind, ext: c.ext),
      );
      lines.add(
        DLine(
          chipEnd,
          Offset(cx, cy + chipH / 2),
          c.kind,
          arrow: false,
          ext: c.ext,
        ),
      );
    }
    laneY += laneH + 30;
  }

  final h = laneY - 10;
  return Diagram(Size(width, h), boxes, lines, labels, ex);
}

/// Bytes em texto curto: 4096 → 4K.
String shortBytes(int b) {
  if (b >= 1 << 30 && b % (1 << 30) == 0) return '${b >> 30}G';
  if (b >= 1 << 20 && b % (1 << 20) == 0) return '${b >> 20}M';
  if (b >= 1 << 10 && b % (1 << 10) == 0) return '${b >> 10}K';
  return '$b';
}

/// O diagrama do sistema, em duas faixas (instruções e dados), com o que o
/// documento declara em `memory` e as janelas que o `platform show` resolveu.
///
/// [memories] é o `resolved.memories` do `platform show`, quando o Tools o
/// informa: com ele cada memória mostra o endereço real e o fim, e os buracos
/// entre elas aparecem como uma caixa.
Diagram buildTopDiagram(
  Map<String, dynamic> document,
  List<Region> peripherals, {
  List<ResolvedMemory> memories = const [],
}) {
  final boxes = <DBox>[];
  final lines = <DLine>[];

  const left = 24.0;
  const cpuW = 150.0;
  const busX = left + cpuW + 130;
  const cellW = 178.0;
  const cellH = 54.0;
  const cellGap = 14.0;
  const maxCols = 5;
  const width = busX + maxCols * (cellW + cellGap) + 24;

  final Map<dynamic, dynamic> memory = document['memory'] is Map
      ? document['memory'] as Map<dynamic, dynamic>
      : const {};
  List<Map<dynamic, dynamic>> segments(String side) => [
    if (memory[side] is List)
      for (final s in memory[side] as List)
        if (s is Map) s,
  ];

  ({String label, String sub, BoxTone tone}) item(
    String title,
    Map<dynamic, dynamic> s,
  ) => (
    label: s['type'] == null ? title : '$title (${s['type']})',
    sub: [
      '${s['base'] ?? '?'}${s['_end'] == null ? '' : ' a ${s['_end']}'} · '
          '${s['size'] ?? '?'}',
      if (s['on_bus'] == true) 'no barramento',
    ].join(' · '),
    tone: BoxTone.memory,
  );

  // Uma faixa: o barramento e as caixas abaixo dele. Devolve a altura usada.
  double band(
    double y0,
    String title,
    List<({String label, String sub, BoxTone tone})> items,
    List<Map<dynamic, dynamic>> side,
  ) {
    const laneH = 34.0;
    final caches = [
      for (final s in side)
        if (s['cache'] case {'size_bits': final Object bits}) '$bits bits',
    ];
    const cacheW = 96.0;
    boxes.add(
      DBox(
        Rect.fromLTWH(busX, y0, width - busX - 24, laneH),
        title,
        tone: BoxTone.bus,
      ),
    );
    final laneMid = y0 + laneH / 2;
    if (caches.isEmpty) {
      lines.add(
        DLine(
          Offset(left + cpuW, laneMid),
          Offset(busX, laneMid),
          LinkKind.data,
        ),
      );
    } else {
      boxes.add(
        DBox(
          Rect.fromLTWH(busX - 8 - cacheW, y0 + 2, cacheW, laneH - 4),
          'Cache',
          sub: caches.join(', '),
        ),
      );
      lines.add(
        DLine(
          Offset(left + cpuW, laneMid),
          Offset(busX - 8 - cacheW, laneMid),
          LinkKind.data,
        ),
      );
      lines.add(
        DLine(
          Offset(busX - 8 - cacheW, laneMid),
          Offset(busX - 8, laneMid),
          LinkKind.data,
        ),
      );
    }
    var y = y0 + laneH + 22;
    var col = 0;
    for (final it in items) {
      final x = busX + col * (cellW + cellGap);
      boxes.add(
        DBox(
          Rect.fromLTWH(x, y, cellW, cellH),
          it.label,
          sub: it.sub,
          tone: it.tone,
        ),
      );
      lines.add(
        DLine(
          Offset(x + cellW / 2, y0 + laneH),
          Offset(x + cellW / 2, y),
          LinkKind.data,
        ),
      );
      col++;
      if (col == maxCols) {
        col = 0;
        y += cellH + 22;
      }
    }
    if (col != 0) y += cellH + 22;
    return y - y0;
  }

  final instructions = segments('instructions');
  final data = segments('data');
  const top = 36.0;
  // Depois da primeira memória a `base` não é escrita: ela segue a anterior.
  List<Map<dynamic, dynamic>> based(String side) {
    final slots = memorySlots(
      document,
      side,
      resolved: memories,
      freeData: true,
    );
    return [
      for (final (i, s) in segments(side).indexed)
        {
          ...s,
          if (i < slots.length && slots[i].base != null)
            'base': s['base'] ?? addressText(slots[i].base!),
          if (i < slots.length && slots[i].end != null)
            '_end': addressText(slots[i].end!),
          if (s['storage'] == 'lut') 'type': '${s['type']}, LUTs',
        },
    ];
  }

  // As caixas de um lado: as memórias em ordem de endereço, e uma caixa para
  // cada buraco entre elas.
  List<({String label, String sub, BoxTone tone})> sideItems(
    String side,
    List<Map<dynamic, dynamic>> placed,
  ) {
    final title = side == 'data' ? 'Dados' : 'Instruções';
    final slots = memorySlots(
      document,
      side,
      resolved: memories,
      freeData: true,
    );
    final entries = <(int, ({String label, String sub, BoxTone tone}))>[
      for (final (i, s) in placed.indexed)
        (
          parseAddress(s['base']) ?? i,
          item(placed.length > 1 ? '$title ${i + 1}' : title, s),
        ),
      for (final hole in holesBetween(slots))
        (
          hole.base,
          (
            label: 'Buraco',
            sub:
                '${addressText(hole.base)} a ${addressText(hole.end)} · lê zero',
            tone: BoxTone.block,
          ),
        ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final e in entries) e.$2];
  }

  final placed = based('instructions');
  final hI = band(top, 'Barramento de instruções', [
    if (memory['boot'] case final Map<dynamic, dynamic> boot)
      item('BOOT_MEMORY', boot),
    ...sideItems('instructions', placed),
  ], instructions);
  final yD = top + hI + 16;
  final hD = band(yD, 'Barramento de dados', [
    ...sideItems('data', based('data')),
    for (final p in peripherals)
      (
        label: p.name,
        sub: [?p.kind, '${p.base} · ${shortBytes(p.sizeBytes)}'].join(' · '),
        tone: BoxTone.peripheral,
      ),
  ], data);
  final height = yD + hD + 16;

  // A CPU ocupa o lado esquerdo, com uma porta por faixa.
  boxes.add(
    DBox(
      Rect.fromLTWH(left, top, cpuW, height - top - 16),
      'CPU',
      sub: 'pipeline de 5 estágios',
      tone: BoxTone.container,
    ),
  );
  final labels = <DLabel>[
    DLabel(const Offset(left + 8, top + 56), 'IF (busca)'),
    DLabel(Offset(left + 8, yD + 56), 'MEM (dados)'),
  ];

  return Diagram(Size(width, height), boxes, lines, labels);
}

const _extColors = {
  'M': Color(0xFFE57373),
  'Zmmul': Color(0xFFEF9A9A),
  'Zicsr': Color(0xFF64B5F6),
  'Zicntr': Color(0xFF4DD0E1),
  'Zihpm': Color(0xFF4DB6AC),
  'Sscofpmf': Color(0xFF81C784),
  'Zifencei': Color(0xFFFFB74D),
  'Zicond': Color(0xFFBA68C8),
  'Zimop': Color(0xFFF06292),
  'Zihintpause': Color(0xFFA1887F),
  'Zihintntl': Color(0xFF90A4AE),
  'Zicclsm': Color(0xFFDCE775),
  'AccessFaults': Color(0xFFFF8A65),
  'E': Color(0xFF9575CD),
};

/// A cor da extensão no diagrama.
Color extensionColor(String ext) => _extColors[ext] ?? const Color(0xFF9E9E9E);

class _DiagramPainter extends CustomPainter {
  _DiagramPainter(this.diagram, this.scheme);
  final Diagram diagram;
  final ColorScheme scheme;

  Color _kind(LinkKind k) => switch (k) {
    LinkKind.data => scheme.onSurface.withValues(alpha: 0.75),
    LinkKind.control => const Color(0xFF42A5F5),
    LinkKind.stall => const Color(0xFFFFA726),
    LinkKind.redirect => const Color(0xFFAB47BC),
  };

  void _text(
    Canvas c,
    String s,
    Offset at, {
    double w = 200,
    double size = 11,
    Color? color,
    bool bold = false,
    TextAlign align = TextAlign.left,
    int lines = 2,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontSize: size,
          color: color ?? scheme.onSurface,
          fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: align,
      maxLines: lines,
      ellipsis: '…',
    )..layout(maxWidth: w);
    tp.paint(c, at);
  }

  double _textH(String s, double w, double size, int lines) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(fontSize: size),
      ),
      textDirection: TextDirection.ltr,
      maxLines: lines,
    )..layout(maxWidth: w);
    return tp.height;
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final b in diagram.boxes) {
      final r = RRect.fromRectAndRadius(b.rect, const Radius.circular(6));
      final ext = b.ext == null ? null : extensionColor(b.ext!);
      final fill = Paint()
        ..color = switch (b.tone) {
          BoxTone.container => scheme.onSurface.withValues(alpha: 0.07),
          BoxTone.bus =>
            ext != null
                ? ext.withValues(alpha: 0.35)
                : scheme.surfaceContainerHigh,
          BoxTone.memory => scheme.tertiaryContainer.withValues(alpha: 0.6),
          BoxTone.peripheral => scheme.secondaryContainer.withValues(
            alpha: 0.6,
          ),
          BoxTone.block =>
            ext != null ? ext.withValues(alpha: 0.35) : scheme.surfaceContainer,
        };
      canvas.drawRRect(r, fill);
      final border = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = ext != null ? 2 : 1
        ..color = ext ?? scheme.outline;
      if (b.dashed) {
        _dashed(canvas, b.rect, border);
      } else {
        canvas.drawRRect(r, border);
      }
      if (b.tone == BoxTone.container) {
        _text(
          canvas,
          b.label,
          b.rect.topLeft + const Offset(10, 8),
          w: b.rect.width - 20,
          size: 14,
          bold: true,
        );
        if (b.sub != null) {
          _text(
            canvas,
            b.sub!,
            b.rect.topLeft + const Offset(10, 28),
            w: b.rect.width - 20,
            size: 10,
          );
        }
      } else if (b.tone == BoxTone.bus && b.rect.width < 60) {
        canvas.save();
        canvas.translate(b.rect.center.dx, b.rect.center.dy);
        canvas.rotate(-math.pi / 2);
        _text(
          canvas,
          b.label,
          Offset(-b.rect.height / 2 + 8, -7),
          w: b.rect.height - 16,
          size: 11,
          bold: true,
          align: TextAlign.center,
          lines: 1,
        );
        canvas.restore();
      } else if (b.label.isNotEmpty) {
        final hasSub = b.sub != null;
        final labelH = _textH(b.label, b.rect.width - 12, 11, 2);
        final subH = hasSub ? _textH(b.sub!, b.rect.width - 12, 9, 2) : 0.0;
        final startY =
            b.rect.top + math.max(3.0, (b.rect.height - labelH - subH) / 2);
        _text(
          canvas,
          b.label,
          Offset(b.rect.left + 6, startY),
          w: b.rect.width - 12,
          size: 11,
          bold: true,
          align: TextAlign.center,
        );
        if (hasSub) {
          _text(
            canvas,
            b.sub!,
            Offset(b.rect.left + 6, startY + labelH),
            w: b.rect.width - 12,
            size: 9,
            color: scheme.onSurfaceVariant,
            align: TextAlign.center,
          );
        }
      }
      var bx = b.rect.right - 4;
      for (final badge in b.badges.reversed) {
        final tp = TextPainter(
          text: TextSpan(
            text: '+$badge',
            style: const TextStyle(
              fontSize: 8,
              color: Colors.black,
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final rect = Rect.fromLTWH(
          bx - tp.width - 6,
          b.rect.top - 7,
          tp.width + 6,
          13,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(7)),
          Paint()..color = extensionColor(badge),
        );
        tp.paint(canvas, Offset(rect.left + 3, rect.top + 1.5));
        bx = rect.left - 3;
      }
    }

    for (final l in diagram.lines) {
      final p = Paint()
        ..color = l.ext != null ? extensionColor(l.ext!) : _kind(l.kind)
        ..strokeWidth = l.ext != null ? 2.2 : 1.6;
      canvas.drawLine(l.a, l.b, p);
      if (l.arrow) {
        final d = (l.b - l.a);
        final len = d.distance;
        if (len > 0) {
          final u = d / len;
          final n = Offset(-u.dy, u.dx);
          final tip = l.b;
          final path = Path()
            ..moveTo(tip.dx, tip.dy)
            ..lineTo(tip.dx - u.dx * 8 + n.dx * 4, tip.dy - u.dy * 8 + n.dy * 4)
            ..lineTo(tip.dx - u.dx * 8 - n.dx * 4, tip.dy - u.dy * 8 - n.dy * 4)
            ..close();
          canvas.drawPath(path, p..style = PaintingStyle.fill);
        }
      }
    }

    for (final t in diagram.labels) {
      _text(
        canvas,
        t.text,
        t.at,
        w: 700,
        size: t.small ? 10 : 11,
        color: t.small ? scheme.onSurfaceVariant : null,
        bold: !t.small,
        lines: 1,
      );
    }
  }

  void _dashed(Canvas c, Rect r, Paint p) {
    const dash = 6.0;
    const space = 4.0;
    void edge(Offset a, Offset b) {
      final total = (b - a).distance;
      final u = (b - a) / total;
      var d = 0.0;
      while (d < total) {
        c.drawLine(a + u * d, a + u * math.min(d + dash, total), p);
        d += dash + space;
      }
    }

    edge(r.topLeft, r.topRight);
    edge(r.topRight, r.bottomRight);
    edge(r.bottomRight, r.bottomLeft);
    edge(r.bottomLeft, r.topLeft);
  }

  @override
  bool shouldRepaint(_DiagramPainter old) =>
      old.diagram != diagram || old.scheme != scheme;
}

/// O diagrama com zoom e arraste. A roda do mouse rola a página; o zoom é com
/// Ctrl e a roda ou com os botões, e arrastar move o desenho. Ele abre
/// ajustado à área, para se ver inteiro.
class DiagramView extends StatefulWidget {
  const DiagramView({super.key, required this.diagram, this.height = 520});
  final Diagram diagram;
  final double height;

  @override
  State<DiagramView> createState() => _DiagramViewState();
}

class _DiagramViewState extends State<DiagramView> {
  static const _minScale = 0.1;
  static const _maxScale = 3.0;

  final _controller = TransformationController();
  Size _viewport = Size.zero;
  Size? _fittedFor;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double get _scale => _controller.value.entry(0, 0);

  /// A matriz que mostra o desenho inteiro, centrado, sem passar do tamanho 1.
  Matrix4 _fit() {
    final d = widget.diagram.size;
    if (_viewport.isEmpty || d.isEmpty) return Matrix4.identity();
    final s = math
        .min(
          1.0,
          math.min(_viewport.width / d.width, _viewport.height / d.height),
        )
        .clamp(_minScale, 1.0);
    final dx = math.max(0.0, (_viewport.width - d.width * s) / 2);
    final dy = math.max(0.0, (_viewport.height - d.height * s) / 2);
    return Matrix4.translationValues(
      dx,
      dy,
      0,
    ).multiplied(Matrix4.diagonal3Values(s, s, 1));
  }

  void _refit() => _controller.value = _fit();

  /// Muda o zoom por [factor] em torno de [focal] (o centro, se não vier).
  void _zoom(double factor, [Offset? focal]) {
    final now = _scale;
    final next = (now * factor).clamp(_minScale, _maxScale);
    final applied = next / now;
    final c = focal ?? Offset(_viewport.width / 2, _viewport.height / 2);
    _controller.value = Matrix4.translationValues(c.dx, c.dy, 0)
        .multiplied(Matrix4.diagonal3Values(applied, applied, 1))
        .multiplied(Matrix4.translationValues(-c.dx, -c.dy, 0))
        .multiplied(_controller.value);
  }

  /// Ctrl com a roda dá zoom. Sem Ctrl o evento fica para a página rolar.
  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (!HardwareKeyboard.instance.isControlPressed) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (e) {
      final scroll = e as PointerScrollEvent;
      _zoom(scroll.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1, scroll.localPosition);
    });
  }

  @override
  void didUpdateWidget(DiagramView old) {
    super.didUpdateWidget(old);
    if (old.diagram.size != widget.diagram.size) _fittedFor = null;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, box) {
          _viewport = box.biggest;
          // Ajusta na primeira vez, ou quando o desenho muda de tamanho.
          if (_fittedFor != widget.diagram.size) {
            _fittedFor = widget.diagram.size;
            _controller.value = _fit();
          }
          return Stack(
            children: [
              Listener(
                onPointerSignal: _wheel,
                child: InteractiveViewer(
                  transformationController: _controller,
                  constrained: false,
                  // Sem isto a roda do mouse daria zoom e rolaria a página ao
                  // mesmo tempo; o zoom é nosso (Ctrl e botões).
                  scaleEnabled: false,
                  minScale: _minScale,
                  maxScale: _maxScale,
                  boundaryMargin: const EdgeInsets.all(400),
                  child: CustomPaint(
                    size: widget.diagram.size,
                    painter: _DiagramPainter(widget.diagram, scheme),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: Material(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(8),
                  elevation: 1,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: const ValueKey('diagram-zoom-out'),
                        tooltip: 'Diminuir (Ctrl e roda para baixo)',
                        icon: const Icon(Icons.remove),
                        onPressed: () => _zoom(1 / 1.25),
                      ),
                      IconButton(
                        key: const ValueKey('diagram-zoom-in'),
                        tooltip: 'Aumentar (Ctrl e roda para cima)',
                        icon: const Icon(Icons.add),
                        onPressed: () => _zoom(1.25),
                      ),
                      IconButton(
                        key: const ValueKey('diagram-fit'),
                        tooltip: 'Ajustar à área',
                        icon: const Icon(Icons.fit_screen),
                        onPressed: _refit,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A legenda: uma linha por extensão ligada, com o que ela adiciona e muda.
class DiagramLegend extends StatelessWidget {
  const DiagramLegend({super.key, required this.active});
  final List<String> active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (active.isEmpty) {
      return const Text('Só a base: nenhuma extensão ligada.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final e in active)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 14,
                  height: 14,
                  margin: const EdgeInsets.only(top: 3, right: 10),
                  decoration: BoxDecoration(
                    color: extensionColor(e),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e, style: theme.textTheme.titleSmall),
                      for (final a in extensionEffects[e]!.adds)
                        Text('+ $a', style: theme.textTheme.bodySmall),
                      for (final c in extensionEffects[e]!.changes)
                        Text('~ $c', style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
