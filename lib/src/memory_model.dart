/// A memória de uma plataforma no formato do `platform.yaml` do Tools:
/// o bloco `memory` (`boot`, `instructions`, `data`), a largura do endereço
/// e o que muda quando a memória de inicialização cresce.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'yaml_text.dart';

/// Largura mínima e máxima do endereço físico (`address_bits`).
const minAddressBits = 16;
const maxAddressBits = 64;

/// Quantos bytes uma expressão de tamanho do `platform.yaml` vale:
/// `4K`, `1M-4K`, `1K+8`, `0x1000` ou um inteiro. Null se não entende.
int? evalBytes(Object? value) {
  if (value is int) return value;
  if (value is! String) return null;
  final text = value.replaceAll(' ', '');
  if (text.isEmpty) return null;
  var total = 0;
  var sign = 1;
  final term = RegExp(r'([+-]?)(0x[0-9a-fA-F]+|\d+)([KMG]?)');
  var pos = 0;
  for (final m in term.allMatches(text)) {
    if (m.start != pos) return null;
    pos = m.end;
    if (m.group(1) == '-') sign = -1;
    if (m.group(1) == '+') sign = 1;
    final number = int.parse(m.group(2)!);
    final unit = switch (m.group(3)) {
      'K' => 1024,
      'M' => 1 << 20,
      'G' => 1 << 30,
      _ => 1,
    };
    total += sign * number * unit;
    sign = 1;
  }
  return pos == text.length ? total : null;
}

/// Texto de um tamanho em bytes como o `platform.yaml` o escreve (`4K`).
String sizeText(int bytes) {
  if (bytes >= 1 << 20 && bytes % (1 << 20) == 0) return '${bytes >> 20}M';
  if (bytes >= 1024 && bytes % 1024 == 0) return '${bytes >> 10}K';
  return '$bytes';
}

/// O problema do tamanho escrito para a memória de inicialização, ou null se
/// vale: um número (com K ou M) que é potência de 2, de pelo menos 16 bytes,
/// pois `BOOT_MEMORY_BITS` é o expoente do tamanho. Pode ser menor que 1K
/// (512, 256…).
String? bootSizeProblem(String text) {
  final bytes = evalBytes(text.trim());
  if (bytes == null) return 'Escreva um tamanho: 512, 4K, 8K…';
  if (bytes < 16 || (bytes & (bytes - 1)) != 0) {
    return 'O tamanho precisa ser potência de 2, de pelo menos 16 bytes (ex.: 512, 4K).';
  }
  return null;
}

/// Janela de um periférico: o menor múltiplo de potência de 2, de pelo
/// menos 16 bytes, que contém os [sizeBytes] de registradores.
int windowBytes(int sizeBytes) {
  var w = 16;
  while (w < sizeBytes) {
    w <<= 1;
  }
  return w;
}

/// Os periféricos de um `platform.yaml` como mapa nome → `{base, size}`.
Map<String, Map<String, dynamic>> peripheralsOf(Map<String, dynamic> doc) {
  final node = doc['peripherals'];
  if (node is! Map) return {};
  return {
    for (final e in node.entries)
      if (e.value is Map)
        '${e.key}': {
          for (final f in (e.value as Map).entries) '${f.key}': f.value,
        },
  };
}

/// Os segmentos de memória (`boot`, `instructions` e `data`) como uma lista
/// de `(nome, base, bytes)`, para conferir sobreposição e largura. Com mais
/// de um segmento num lado, o nome leva o número (`Memória de Dados 2`).
List<({String name, int base, int bytes})> segmentsOf(
  Map<String, dynamic> memory,
) {
  final out = <({String name, int base, int bytes})>[];
  final boot = memory['boot'];
  if (boot is Map) {
    out.add((
      name: 'BOOT_MEMORY',
      base: evalBytes(boot['base']) ?? 0,
      bytes: evalBytes(boot['size']) ?? 0,
    ));
  }
  for (final side in ['instructions', 'data']) {
    final list = memory[side];
    if (list is! List) continue;
    final title = side == 'instructions'
        ? 'Memória de Instruções'
        : 'Memória de Dados';
    var i = 0;
    for (final s in list) {
      if (s is! Map) continue;
      i++;
      out.add((
        name: list.length > 1 ? '$title $i' : title,
        base: evalBytes(s['base']) ?? 0,
        bytes: evalBytes(s['size']) ?? 0,
      ));
    }
  }
  return out;
}

/// Menor largura de endereço em que o mapa do [platform] cabe: a maior
/// extremidade entre os segmentos de memória e as janelas dos periféricos.
int requiredAddressBits(Map<String, dynamic> platform) {
  var end = 0;
  var memEnd = 0;
  final memory = platform['memory'];
  if (memory is Map) {
    for (final s in segmentsOf({
      for (final e in memory.entries) '${e.key}': e.value,
    })) {
      if (s.base + s.bytes > end) end = s.base + s.bytes;
      if (s.base + s.bytes > memEnd) memEnd = s.base + s.bytes;
    }
  }
  for (final e in peripheralsOf(platform).entries) {
    final base = evalBytes(e.value['base']);
    final size = evalBytes(e.value['size']);
    if (base == null || size == null) continue;
    final window = windowBytes(size);
    if (base + window > end) end = base + window;
  }
  // O bit mais significativo separa memórias (metade de baixo) de periféricos
  // (metade de cima): com periféricos, a memória pede um bit a mais.
  if (peripheralsOf(platform).isNotEmpty &&
      memEnd > 1 &&
      (memEnd - 1).bitLength + 1 > (end <= 1 ? 0 : (end - 1).bitLength)) {
    end = 1 << (memEnd - 1).bitLength + 1;
  }
  final bits = end <= 1 ? minAddressBits : (end - 1).bitLength;
  return bits < minAddressBits ? minAddressBits : bits;
}

/// Tipos de memória de um segmento e o que cada um é.
const segmentTypes = ['onchip', 'emulated', 'flash', 'sdram', 'sram'];

/// Um segmento de `memory.instructions` ou `memory.data` em edição.
/// `onBus` falso é a memória interna (porta direta do núcleo, sempre
/// `onchip`); verdadeiro é a externa, no barramento. O que o app não edita
/// (chaves desconhecidas) vai em [extra] e é preservado.
class SegmentDraft {
  SegmentDraft({
    required this.type,
    required this.onBus,
    required this.base,
    required this.size,
    this.latencyFirst,
    this.latencyNext,
    this.sectorBytes,
    this.cacheBits,
    Map<String, dynamic>? extra,
  }) : extra = extra ?? {};

  String type;
  bool onBus;

  /// Endereço do segmento; null se o texto digitado não é válido.
  int? base;

  /// Tamanho como o arquivo o escreve (`252K`).
  String size;

  /// Latência do primeiro acesso e dos seguintes, só na memória `emulated`.
  int? latencyFirst;
  int? latencyNext;

  /// Setor de apagamento da FLASH emulada, em bytes.
  int? sectorBytes;

  /// Tamanho da cache em bits; null se o segmento não tem cache.
  int? cacheBits;

  final Map<String, dynamic> extra;

  static const _known = {
    'type',
    'base',
    'size',
    'on_bus',
    'latency',
    'sector_bytes',
    'cache',
  };

  factory SegmentDraft.fromMap(Map<dynamic, dynamic> m) {
    final type = '${m['type'] ?? 'onchip'}';
    final onBusRaw = m['on_bus'];
    final latency = m['latency'];
    final cache = m['cache'];
    final sector = m['sector_bytes'];
    final cacheBits = cache is Map ? cache['size_bits'] : null;
    return SegmentDraft(
      type: type,
      // Sem `on_bus`, só o `onchip` é interno.
      onBus: onBusRaw is bool ? onBusRaw : type != 'onchip',
      base: evalBytes(m['base']),
      size: '${m['size'] ?? ''}',
      latencyFirst: latency is Map && latency['first'] is int
          ? latency['first'] as int
          : null,
      latencyNext: latency is Map && latency['next'] is int
          ? latency['next'] as int
          : null,
      sectorBytes: sector is int ? sector : null,
      cacheBits: cache is Map
          ? (cacheBits is int ? cacheBits : MemoryModel.defaultCacheBits)
          : null,
      extra: {
        for (final e in m.entries)
          if (!_known.contains('${e.key}')) '${e.key}': _deep(e.value),
      },
    );
  }

  SegmentDraft copy() => SegmentDraft(
    type: type,
    onBus: onBus,
    base: base,
    size: size,
    latencyFirst: latencyFirst,
    latencyNext: latencyNext,
    sectorBytes: sectorBytes,
    cacheBits: cacheBits,
    extra: {...extra},
  );

  /// O segmento como o `platform.yaml` o escreve: `type`, `base`, `size`,
  /// `on_bus` (sempre, nos dois lados), e `latency` e `sector_bytes` só na
  /// emulada, e `cache` só se há cache.
  Map<String, dynamic> toMap() => {
    'type': type,
    'base': base,
    'size': size,
    'on_bus': onBus,
    if (type == 'emulated' && (latencyFirst != null || latencyNext != null))
      'latency': {'first': latencyFirst ?? 1, 'next': latencyNext ?? 1},
    if (type == 'emulated' && sectorBytes != null) 'sector_bytes': sectorBytes,
    if (cacheBits != null) 'cache': {'size_bits': cacheBits},
    ...extra,
  };
}

/// O bloco `memory` em edição: a memória de inicialização e os segmentos de
/// instruções e de dados, internos (no Core) ou externos (no barramento),
/// quantos forem.
class MemoryDraft {
  MemoryDraft({
    required this.bootBase,
    required this.bootBytes,
    required this.instructions,
    required this.data,
  });

  int bootBase;
  int bootBytes;
  final List<SegmentDraft> instructions;
  final List<SegmentDraft> data;

  factory MemoryDraft.fromMemory(Map<String, dynamic> memory) {
    List<SegmentDraft> side(String key) {
      final list = memory[key];
      return list is List
          ? [
              for (final s in list)
                if (s is Map) SegmentDraft.fromMap(s),
            ]
          : [];
    }

    final boot = memory['boot'];
    return MemoryDraft(
      bootBase: boot is Map ? (evalBytes(boot['base']) ?? 0) : 0,
      bootBytes: boot is Map ? (evalBytes(boot['size']) ?? 4096) : 4096,
      instructions: side('instructions'),
      data: side('data'),
    );
  }

  factory MemoryDraft.fromDoc(Map<String, dynamic> doc) =>
      MemoryDraft.fromMemory(
        doc['memory'] is Map ? _deepMap(doc['memory'] as Map) : {},
      );

  MemoryDraft copy() => MemoryDraft(
    bootBase: bootBase,
    bootBytes: bootBytes,
    instructions: [for (final s in instructions) s.copy()],
    data: [for (final s in data) s.copy()],
  );

  /// Muda o tamanho da memória de inicialização. O primeiro segmento de
  /// instruções, que começa logo depois dela, acompanha.
  void setBootBytes(int bytes) {
    final oldEnd = bootBase + bootBytes;
    bootBytes = bytes;
    if (instructions.isNotEmpty && instructions.first.base == oldEnd) {
      instructions.first.base = bootBase + bytes;
    }
  }

  /// O bloco `memory` como mapa para o `platform.yaml`.
  Map<String, dynamic> toMemory() => {
    'boot': {'base': bootBase, 'size': sizeText(bootBytes)},
    'instructions': [for (final s in instructions) s.toMap()],
    'data': [for (final s in data) s.toMap()],
  };

  /// Um endereço livre, alinhado a [alignTo], logo depois de todos os
  /// segmentos de memória, para um segmento novo.
  /// Se uma memória de dados colide com a de inicialização, as de instruções
  /// ou outra de dados, o segmento e o endereço livre logo depois das outras
  /// (alinhado a 4K), por exemplo o fim das instruções. Null sem colisão.
  ({SegmentDraft segment, int base})? overlapFix() {
    final others = <(SegmentDraft?, int, int)>[
      (null, bootBase, bootBase + bootBytes),
      for (final s in [...instructions, ...data])
        (s, s.base ?? 0, (s.base ?? 0) + (evalBytes(s.size) ?? 0)),
    ];
    for (final d in data) {
      final b = d.base;
      final z = evalBytes(d.size);
      if (b == null || z == null) continue;
      var end = 0;
      var clash = false;
      for (final (s, ob, oe) in others) {
        if (identical(s, d)) continue;
        if (b < oe && ob < b + z) clash = true;
        if (oe > end) end = oe;
      }
      if (clash) return (segment: d, base: (end + 0xFFF) ~/ 0x1000 * 0x1000);
    }
    return null;
  }

  int nextFreeBase(int alignTo) {
    var end = bootBase + bootBytes;
    for (final s in [...instructions, ...data]) {
      final e = (s.base ?? 0) + (evalBytes(s.size) ?? 0);
      if (e > end) end = e;
    }
    final a = alignTo < 1 ? 1 : alignTo;
    return (end + a - 1) ~/ a * a;
  }
}

bool _powerOfTwo(int v) => v > 0 && (v & (v - 1)) == 0;

/// O primeiro problema de um segmento, ou null: tamanho, endereço, tipo,
/// `on_bus` exigido pelos tipos que não são `onchip`, cache que só existe
/// sobre memória no barramento e `size_bits` potência de 2 de ao menos 256.
String? segmentProblem(
  SegmentDraft s,
  String label, {
  bool instructions = true,
}) {
  if (!segmentTypes.contains(s.type)) {
    return '$label: tipo "${s.type}" desconhecido.';
  }
  if (s.type == 'flash' && !instructions) {
    return '$label: a FLASH só existe na memória de instruções.';
  }
  final bytes = evalBytes(s.size);
  if (bytes == null || bytes <= 0) {
    return '$label: tamanho inválido ("${s.size}").';
  }
  if (s.base == null) return '$label: endereço inválido.';
  if (s.type != 'onchip' && !s.onBus) {
    return '$label: memória ${s.type} só existe no barramento (externa).';
  }
  if (s.cacheBits != null) {
    if (!s.onBus) {
      return '$label: a cache só existe sobre memória externa (no barramento).';
    }
    if (!_powerOfTwo(s.cacheBits!) || s.cacheBits! < 256) {
      return '$label: o tamanho da cache precisa ser potência de 2 de pelo menos 256 bits.';
    }
  }
  if (s.type == 'emulated') {
    if ((s.latencyFirst ?? 0) < 1 || (s.latencyNext ?? 0) < 1) {
      return '$label: a latência da memória emulada precisa ser de pelo menos 1 ciclo.';
    }
    if (s.sectorBytes != null && !_powerOfTwo(s.sectorBytes!)) {
      return '$label: o setor precisa ser potência de 2.';
    }
  }
  return null;
}

/// O mapa depois de uma mudança: o bloco `memory`, o ponto de entrada, o
/// mínimo de bits de endereço e o problema encontrado (null se está certo).
class MemoryPlan {
  MemoryPlan(
    this.memory,
    this.entry,
    this.neededBits,
    this.error,
    this.flash, [
    this.reserved,
  ]);

  final Map<String, dynamic> memory;
  final int? entry;
  final int neededBits;
  final String? error;

  /// O bloco `flash:` com os bancos já deslocados, ou null se a plataforma
  /// não tem bancos.
  final Map<String, dynamic>? flash;

  /// O bloco `reserved:` com as palavras do host (`stdout`, `tohost`,
  /// `fromhost`) no topo do primeiro segmento de dados, ou null se esse
  /// segmento não mudou de fim.
  final Map<String, dynamic>? reserved;
}

Map<String, dynamic> _deepMap(Map<dynamic, dynamic> m) => {
  for (final e in m.entries) '${e.key}': _deep(e.value),
};

Object? _deep(Object? v) => switch (v) {
  Map() => _deepMap(v),
  List() => [for (final x in v) _deep(x)],
  _ => v,
};

/// Confere o bloco [memory] (o do [platform] se não for dado): cada segmento,
/// a sobreposição entre eles e quantos bits de endereço o mapa pede. Se o
/// primeiro segmento de instruções mudou de lugar em relação ao [platform], o
/// ponto de entrada que apontava para ele e os bancos da FLASH o acompanham.
MemoryPlan planMemory(
  Map<String, dynamic> platform, {
  Map<String, dynamic>? memory,
}) {
  final original = platform['memory'] is Map
      ? _deepMap(platform['memory'] as Map)
      : <String, dynamic>{};
  final next = memory ?? original;
  final flashRaw = platform['flash'];
  final Map<String, dynamic>? flash = flashRaw is Map
      ? _deepMap(flashRaw)
      : null;
  final bootEntry = (platform['boot'] as Map?)?['entry'];
  int? entry = bootEntry is int ? bootEntry : null;
  String? error;

  // Cada segmento, com o nome do lado e o número.
  final draft = MemoryDraft.fromMemory(next);
  for (final entry in [
    ('Memória de Instruções', draft.instructions, true),
    ('Memória de Dados', draft.data, false),
  ]) {
    for (var i = 0; i < entry.$2.length; i++) {
      final label = entry.$2.length > 1 ? '${entry.$1} ${i + 1}' : entry.$1;
      error ??= segmentProblem(entry.$2[i], label, instructions: entry.$3);
    }
    // Um lado tem no máximo uma memória interna (a porta direta da CPU) e
    // uma cache (HAS_ICACHE e HAS_DCACHE são uma constante cada).
    if (entry.$2.where((s) => !s.onBus).length > 1) {
      error ??= 'A ${entry.$1} só pode ter uma memória interna (no Core).';
    }
    if (entry.$2.where((s) => s.cacheBits != null).length > 1) {
      error ??= 'A ${entry.$1} só pode ter uma cache.';
    }
  }
  error ??= bootSizeProblem(sizeText(draft.bootBytes));
  if (draft.instructions.isEmpty) {
    error ??= 'A Memória de Instruções precisa de pelo menos um segmento.';
  }
  if (draft.data.isEmpty) {
    error ??= 'A Memória de Dados precisa de pelo menos um segmento.';
  }

  // O primeiro segmento de instruções mudou de lugar ou de tamanho: a entrada
  // o segue e os bancos da FLASH são refeitos dentro dele.
  ({int base, int size, int sector})? firstIns(Map<String, dynamic> m) {
    final l = m['instructions'];
    if (l is! List || l.isEmpty || l.first is! Map) return null;
    final s = l.first as Map;
    final b = evalBytes(s['base']);
    final z = evalBytes(s['size']);
    final sector = s['sector_bytes'];
    return b == null || z == null
        ? null
        : (
            base: b,
            size: z,
            sector: sector is int && sector > 0 ? sector : 4096,
          );
  }

  final oldIns = firstIns(original);
  final newIns = firstIns(next);
  if (oldIns != null && newIns != null) {
    if (entry == oldIns.base && newIns.base != oldIns.base) entry = newIns.base;
    final banks = flash?['banks'];
    if (banks is List &&
        (newIns.base != oldIns.base || newIns.size != oldIns.size)) {
      if (newIns.base % 4096 != 0) {
        error ??=
            'A FLASH tem bancos alinhados ao setor de 4 KiB: o endereço da memória de '
            'instruções precisa ser múltiplo de 4K.';
      }
      if (newIns.size != oldIns.size &&
          banks.length == 2 &&
          banks.every((b) => b is Map<String, dynamic>)) {
        // O tamanho mudou: dois bancos lado a lado, em setores inteiros, o A com a metade maior.
        final sectors = newIns.size ~/ newIns.sector;
        final first = (sectors + 1) ~/ 2 * newIns.sector;
        final a = banks[0] as Map<String, dynamic>;
        final b = banks[1] as Map<String, dynamic>;
        flash!['banks'] = [
          {...a, 'base': newIns.base, 'size': sizeText(first)},
          {
            ...b,
            'base': newIns.base + first,
            'size': sizeText(newIns.size - first),
          },
        ];
      } else {
        // Só o endereço mudou: os bancos andam juntos, com os tamanhos do molde.
        final delta = newIns.base - oldIns.base;
        flash!['banks'] = [
          for (final b in banks)
            if (b is Map<String, dynamic>)
              {...b, 'base': (evalBytes(b['base']) ?? 0) + delta},
        ];
      }
    }
  }

  // As palavras reservadas ficam no topo do primeiro segmento de dados: se
  // o fim dele mudou, elas andam junto, mantendo a distância até o fim.
  Map<String, dynamic>? reserved;
  final reservedRaw = platform['reserved'];
  ({int base, int end})? dataSpan(Map<String, dynamic> m) {
    final l = m['data'];
    if (l is! List || l.isEmpty || l.first is! Map) return null;
    final s = l.first as Map;
    final b = evalBytes(s['base']);
    final z = evalBytes(s['size']);
    return b == null || z == null ? null : (base: b, end: b + z);
  }

  final oldData = dataSpan(original);
  final newData = dataSpan(next);
  if (reservedRaw is Map &&
      oldData != null &&
      newData != null &&
      oldData.end != newData.end) {
    reserved = _deepMap(reservedRaw);
    for (final e in reserved.entries) {
      final item = e.value;
      final base = item is Map ? evalBytes(item['base']) : null;
      if (item is! Map ||
          base == null ||
          base < oldData.base ||
          base >= oldData.end) {
        continue;
      }
      final moved = newData.end - (oldData.end - base);
      if (moved < newData.base) {
        error ??=
            'A Memória de Dados é pequena demais para as palavras reservadas do host (${e.key}).';
        break;
      }
      (item as Map<String, dynamic>)['base'] = moved;
    }
  }

  // Sobreposição: ordena pela base e compara cada fim com a base seguinte.
  final sorted = [...segmentsOf(next)]
    ..sort((a, b) => a.base.compareTo(b.base));
  for (var i = 0; i + 1 < sorted.length; i++) {
    final end = sorted[i].base + sorted[i].bytes;
    if (end > sorted[i + 1].base) {
      error ??=
          '${sorted[i].name} (até 0x${end.toRadixString(16).toUpperCase()}) '
          'passa do início de ${sorted[i + 1].name} (0x${sorted[i + 1].base.toRadixString(16).toUpperCase()}). '
          'Reduza uma das memórias.';
    }
  }

  final needed = requiredAddressBits({...platform, 'memory': next});
  return MemoryPlan(next, entry, needed, error, flash, reserved);
}

/// O bloco `flash:` do plano como linhas do `platform.yaml`.
List<String> flashLines(Map<String, dynamic> flash) {
  final lines = <String>[];
  for (final e in flash.entries) {
    if (e.key == 'banks' && e.value is List) {
      lines.add('  banks:');
      for (final b in e.value as List) {
        lines.add(
          '    - {${[for (final f in (b as Map<String, dynamic>).entries) '${f.key}: ${_flow(f.key, f.value)}'].join(', ')}}',
        );
      }
    } else if (e.value is Map || e.value is List) {
      throw StateError(
        'flash.${e.key} tem uma forma que o app não sabe reescrever',
      );
    } else {
      lines.add('  ${e.key}: ${_flow(e.key, e.value)}');
    }
  }
  return lines;
}

String _flow(String key, Object? v) =>
    v is int && {'base', 'entry'}.contains(key)
    ? '0x${v.toRadixString(16).toUpperCase().padLeft(8, '0')}'
    : '$v';

/// Grava no [yaml] o que o [plan] mudou: o bloco `memory`, os bancos da
/// FLASH e o ponto de entrada (só se mudou em relação a [doc]).
void applyPlan(YamlText yaml, Map<String, dynamic> doc, MemoryPlan plan) {
  yaml.replaceBlock('memory', emitLines(plan.memory, 2));
  final oldFlash = doc['flash'];
  if (plan.flash != null && oldFlash is Map && plan.flash!['banks'] != null) {
    yaml.replaceBlock('flash', flashLines(plan.flash!));
  }
  if (plan.reserved != null && doc['reserved'] is Map) {
    yaml.replaceBlock('reserved', emitLines(plan.reserved, 2));
  }
  final oldEntry = (doc['boot'] as Map?)?['entry'];
  if (plan.entry != null && plan.entry != oldEntry) {
    yaml.setNestedScalar(
      'entry',
      '0x${plan.entry!.toRadixString(16).toUpperCase().padLeft(8, '0')}',
    );
  }
}

/// Tamanho da BOOT_MEMORY de um `platform.yaml`, em bytes (0 se não há).
int bootBytesOf(Map<String, dynamic> doc) {
  final boot = (doc['memory'] as Map?)?['boot'];
  return boot is Map ? (evalBytes(boot['size']) ?? 0) : 0;
}

/// Tamanho de cache em bits de um texto: `4096` ou com `K`, `M`
/// (`4K` = 4096 bits). Null se não é um número positivo.
int? parseCacheBits(String text) {
  final bits = evalBytes(text.trim());
  return bits != null && bits > 0 ? bits : null;
}

/// Os valores de memória de um `platform.yaml`.
class MemoryModel {
  MemoryModel({
    required this.rom,
    required this.ram,
    required this.icacheOn,
    required this.icacheBits,
    required this.dcacheOn,
    required this.dcacheBits,
    required this.addressBits,
    required this.requiredBits,
    required this.bootBytes,
    required this.doc,
    this.needsZifencei = false,
  });

  /// Tamanho da Memória de Instruções (ROM) e da de Dados (RAM), como no
  /// arquivo (`252K`).
  final String rom;
  final String ram;

  final bool icacheOn;
  final int icacheBits;
  final bool dcacheOn;
  final int dcacheBits;

  /// `address_bits` do arquivo (32 se ausente) e o mínimo que o mapa pede.
  final int addressBits;
  final int requiredBits;

  /// Tamanho da BOOT_MEMORY em bytes (0 se o arquivo não tem o bloco).
  final int bootBytes;

  /// O `platform.yaml` inteiro, para planejar mudanças sobre ele.
  final Map<String, dynamic> doc;

  /// A memória de inicialização do molde executa `fence.i`: o núcleo
  /// precisa do Zifencei, senão o boot reinicia para sempre (o Tools recusa).
  final bool needsZifencei;

  /// O bloco `core` do molde: `type`, `base` e `extensions`.
  Map<String, dynamic> get core =>
      doc['core'] is Map ? _deepMap(doc['core'] as Map) : {};

  /// Valor de cache usado ao ligar uma cache que o molde tem desligada.
  static const defaultCacheBits = 4096;

  static MemoryModel fromPlatform(
    Map<String, dynamic> doc, {
    bool needsZifencei = false,
  }) {
    final memory = doc['memory'] is Map ? doc['memory'] as Map : const {};
    Map? seg(String side) {
      final list = memory[side];
      return list is List && list.isNotEmpty && list.first is Map
          ? list.first as Map
          : null;
    }

    final ins = seg('instructions');
    final dat = seg('data');
    int bits(Map? s) {
      final v = (s?['cache'] as Map?)?['size_bits'];
      return v is int && v > 0 ? v : defaultCacheBits;
    }

    final address = doc['address_bits'];
    return MemoryModel(
      rom: ins == null ? '' : '${ins['size']}',
      ram: dat == null ? '' : '${dat['size']}',
      icacheOn: ins?['cache'] != null,
      icacheBits: bits(ins),
      dcacheOn: dat?['cache'] != null,
      dcacheBits: bits(dat),
      addressBits: address is int ? address : 32,
      requiredBits: requiredAddressBits(doc),
      bootBytes: bootBytesOf(doc),
      doc: doc,
      needsZifencei: needsZifencei,
    );
  }

  /// O molde de [board]: a plataforma fora de `calibration/` que lista a
  /// placa e tem `top`, como o `new-project` escolhe. Null se não há
  /// exatamente uma.
  static MemoryModel? forBoard(String repo, String board) {
    // Match the SDK's pinned Tools: prefer the board's complete peripheral map.
    final canonical = File(
      p.join(repo, 'src', 'periph-examples', board, 'platform.yaml'),
    );
    if (canonical.existsSync()) {
      final doc = YamlText(canonical.readAsStringSync()).parse();
      if (isNewFormat(doc)) return fromPlatform(doc);
    }
    final found = <MemoryModel>[];
    final src = Directory(p.join(repo, 'src'));
    if (!src.existsSync()) return null;
    for (final family in src.listSync().whereType<Directory>()) {
      for (final dir in family.listSync().whereType<Directory>()) {
        if (p.basename(family.path) == 'calibration') continue;
        final file = File(p.join(dir.path, 'platform.yaml'));
        if (!file.existsSync()) continue;
        final text = file.readAsStringSync();
        if (text.contains('created by `riscv-tools new-project`')) continue;
        final doc = YamlText(text).parse();
        final boards = doc['boards'];
        if (boards is List &&
            boards.contains(board) &&
            doc['top'] != null &&
            isNewFormat(doc)) {
          final boot = File(p.join(dir.path, 'runtime', 'boot_memory.S'));
          final needs =
              boot.existsSync() && boot.readAsStringSync().contains('fence.i');
          found.add(fromPlatform(doc, needsZifencei: needs));
        }
      }
    }
    return found.length == 1 ? found.first : null;
  }

  /// A plataforma de partida da [board] executa `fence.i` na memória de
  /// inicialização, mesmo no formato antigo: o `new-project` parte dela e
  /// recusa um perfil sem Zifencei.
  static bool bootNeedsZifencei(String repo, String board) {
    final src = Directory(p.join(repo, 'src'));
    if (!src.existsSync()) return false;
    for (final family in src.listSync().whereType<Directory>()) {
      if (p.basename(family.path) == 'calibration') continue;
      for (final dir in family.listSync().whereType<Directory>()) {
        final file = File(p.join(dir.path, 'platform.yaml'));
        if (!file.existsSync()) continue;
        final text = file.readAsStringSync();
        if (text.contains('created by `riscv-tools new-project`')) continue;
        final doc = YamlText(text).parse();
        final boards = doc['boards'];
        if (boards is! List || !boards.contains(board) || doc['top'] == null) {
          continue;
        }
        final boot = File(p.join(dir.path, 'runtime', 'boot_memory.S'));
        if (boot.existsSync() && boot.readAsStringSync().contains('fence.i')) {
          return true;
        }
      }
    }
    return false;
  }

  /// Confere a largura escolhida; devolve o motivo do erro, ou null.
  /// [xlen] é a largura da base do núcleo (32 em RV32, 64 em RV64). O endereço
  /// de um acesso é calculado em XLEN bits (o Core não tem MMU nem paginação),
  /// então `ADDR_BITS <= XLEN`; com RV64, menos de 64 bits é válido e comum.
  /// Abaixo do XLEN, o núcleo precisa de [accessFaults] (a regra V-A5 do
  /// Tools): o acesso acima da janela tem de gerar falha de acesso.
  static String? checkAddressBits(
    int? bits, {
    required int needed,
    required int xlen,
    bool accessFaults = true,
  }) {
    if (bits == null) return 'Escreva um número inteiro.';
    if (bits < minAddressBits || bits > maxAddressBits) {
      return 'A largura vai de $minAddressBits a $maxAddressBits bits.';
    }
    if (bits > xlen) {
      return 'A largura do endereço passa do XLEN desta base ($xlen bits): sem MMU, '
          'o endereço é calculado em XLEN bits e o resto ficaria inalcançável.';
    }
    if (bits < needed) {
      return 'O mapa de memória precisa de pelo menos $needed bits.';
    }
    if (bits < xlen && !accessFaults) {
      return 'Com menos de $xlen bits de endereço, o núcleo precisa da extensão '
          'AccessFaults (o acesso fora do mapa tem de gerar falha de acesso).';
    }
    return null;
  }
}

/// Lê o `platform.yaml` de [path] como mapa; vazio se não der.
Map<String, dynamic> readPlatform(String path) {
  final file = File(path);
  if (!file.existsSync()) return {};
  try {
    return YamlText(file.readAsStringSync()).parse();
  } on YamlException {
    return {};
  }
}

/// O `platform.yaml` está no formato do Tools novo: `core` e `memory.boot`
/// (o antigo tinha `profile` e `regions`).
bool isNewFormat(Map<String, dynamic> doc) =>
    doc['core'] is Map &&
    doc['memory'] is Map &&
    (doc['memory'] as Map)['boot'] is Map;

/// O molde padrão, no formato novo, para quando a placa ainda não tem
/// molde no repositório: o do modelo de simulação (`src/simulation/template`),
/// com a memória de inicialização de 4K, 28K de instruções e 32K de dados
/// dentro do chip, núcleo RV32I e nenhum periférico.
Map<String, dynamic> defaultPlatformDoc() => {
  'core': {'type': 32, 'base': 'I', 'extensions': <String>[]},
  'memory': {
    'boot': {'base': 0, 'size': '4K'},
    'instructions': [
      {'type': 'onchip', 'base': 0x1000, 'size': '28K'},
    ],
    'data': [
      {'type': 'onchip', 'base': 0x8000, 'size': '32K'},
    ],
  },
  'boot': {'entry': 0x1000},
};

/// A menor largura de endereço com o bit mais significativo separando o
/// mundo das memórias (metade de baixo) do dos periféricos (metade de cima),
/// e as bases dos periféricos [windows] empacotadas na metade de cima, da
/// maior janela para a menor (cada janela é potência de 2, então fica alinhada).
({int bits, List<int> bases}) compactAddressMap(
  int memoryEnd,
  List<int> windows,
) {
  final order = [for (var i = 0; i < windows.length; i++) i]
    ..sort((a, b) => windows[b].compareTo(windows[a]));
  final total = windows.fold<int>(0, (a, w) => a + w);
  var half = 1 << (minAddressBits - 1);
  while (half < memoryEnd || half < total) {
    half <<= 1;
  }
  final bases = List<int>.filled(windows.length, 0);
  var next = half;
  for (final i in order) {
    bases[i] = next;
    next += windows[i];
  }
  return (bits: half.bitLength, bases: bases);
}
