/// As memórias de cada lado e o que depende do conjunto delas. Que tipos cada
/// lado aceita, em que posição e quantos vêm do `memory_support` do
/// `describe`; aqui só se escreve o `platform.yaml` de acordo, e quem decide
/// se o resultado vale continua sendo o Tools.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'tools/changes.dart';
import 'tools/models.dart';

const memorySides = ['instructions', 'data'];

/// O nome, no `board.memories`, do chip que um `type` do `platform.yaml` usa.
/// Um tipo fora daqui fica dentro da FPGA.
const _boardChip = {'flash': 'nor', 'sdram': 'sdram', 'sram': 'sram'};

/// A cache com que um lado começa quando passa a poder tê-la.
const _defaultCache = {'size_bits': 4096};

/// A memória em LUTs é pequena: é com este tamanho que ela começa.
const lutBytes = 4096;

/// `64M`, `0x1000` ou um número, em bytes; null para o que for expressão.
int? parseBytes(Object? value) {
  if (value is int) return value;
  if (value is! String) return null;
  final text = value.trim();
  if (text.startsWith('0x')) return int.tryParse(text);
  final found = RegExp(r'^(\d+)([KM])?$').firstMatch(text);
  if (found == null) return null;
  final shift = switch (found[2]) {
    'K' => 10,
    'M' => 20,
    _ => 0,
  };
  return int.parse(found[1]!) << shift;
}

/// Bytes como o `platform.yaml` os escreve: `60M`, `4092K` ou o número.
String sizeText(int bytes) => bytes % (1 << 20) == 0
    ? '${bytes >> 20}M'
    : bytes % 1024 == 0
    ? '${bytes >> 10}K'
    : '$bytes';

/// Um endereço como o `platform.yaml` o escreve.
String addressText(int value) =>
    '0x${value.toRadixString(16).toUpperCase().padLeft(8, '0')}';

/// A capacidade do chip da placa para o `type` [type]; null sem o chip ou sem
/// saber o tamanho dele.
int? chipBytes(BoardInfo board, String type) {
  final memory = board.memories[_boardChip[type]];
  final bytes = memory is Map ? memory['bytes'] : null;
  return bytes is int ? bytes : null;
}

/// A placa com os bytes de todos os chips. O `describe` só os diz para a
/// SDRAM; os outros saem dos arquivos de chip da base, na pasta [chips]
/// (`Memory/chips`), que é de onde o Tools também os lê.
BoardInfo boardWithChipSizes(BoardInfo board, String chips) {
  int? read(Object? chip, Object? count) {
    if (chip is! String ||
        !RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$').hasMatch(chip)) {
      return null;
    }
    try {
      final file = File(p.join(chips, '$chip.yaml'));
      final doc = loadYaml(file.readAsStringSync());
      final organization = doc['organization'];
      final words = organization['words'] as int;
      final width = organization['width'] as int;
      return words * width ~/ 8 * (count is int ? count : 1);
    } on Object {
      // Arquivo ausente ou noutro formato: a capacidade fica desconhecida.
      return null;
    }
  }

  final json = deepCopy(board.json) as Map<String, dynamic>;
  final memories = json['memories'];
  if (memories is Map) {
    for (final memory in memories.values) {
      if (memory is Map && memory['bytes'] == null) {
        memory['bytes'] = read(memory['chip'], memory['chips']);
      }
    }
  }
  return BoardInfo(json);
}

// ---- o documento ----------------------------------------------------------

/// As memórias de um lado, na ordem do documento.
List<Map<dynamic, dynamic>> memoriesOf(Object? document, String side) {
  final list = valueAt(document, ['memory', side]);
  return [
    if (list is List)
      for (final memory in list)
        if (memory is Map) memory,
  ];
}

List<Map<dynamic, dynamic>> instructionMemories(Object? document) =>
    memoriesOf(document, 'instructions');

Map<String, List<Map<String, dynamic>>> _copy(Object? document) => {
  for (final side in memorySides)
    side: [
      for (final memory in memoriesOf(document, side))
        deepCopy(memory) as Map<String, dynamic>,
    ],
};

/// O menor múltiplo em potência de dois, a partir de 4K, que cobre [bytes].
int _powerOfTwo(int bytes) {
  var power = 4096;
  while (power < bytes) {
    power <<= 1;
  }
  return power;
}

/// Onde cada memória de um lado começa; null quando um valor é uma expressão.
///
/// Nas instruções a primeira sem `base` começa onde a BOOT_MEMORY termina e as
/// outras onde a anterior termina. Depois de uma primeira dentro do Core, a
/// seguinte começa no fim da janela direta: a potência de dois que cobre a
/// BOOT_MEMORY e essa memória. Os dados são contíguos, salvo com
/// `data_free_base`: cada uma tem a `base` escrita, ou segue a anterior da
/// lista.
///
/// Com [dataDefault], a primeira de dados sem `base` começa onde o Tools a põe
/// ([defaultDataBase]); sem ele ela fica sem endereço conhecido.
List<int?> memoryBases(
  Object? document,
  String side, {
  bool dataDefault = false,
}) {
  final memories = memoriesOf(document, side);
  int? next;
  if (side == 'instructions') {
    final start = parseBytes(valueAt(document, ['memory', 'boot', 'base']));
    final boot = parseBytes(valueAt(document, ['memory', 'boot', 'size']));
    next = start == null || boot == null ? null : start + boot;
  } else if (dataDefault) {
    next = defaultDataBase(document);
  }
  final bases = <int?>[];
  for (final (i, memory) in memories.indexed) {
    // `auto` fica onde a falta da `base` a poria: quem decide é o Tools.
    final written = memory['base'] == 'auto' ? null : memory['base'];
    final base = written == null ? next : parseBytes(written);
    final size = parseBytes(memory['size']);
    bases.add(base);
    next = base == null || size == null ? null : base + size;
    if (i == 0 &&
        side == 'instructions' &&
        memories.length > 1 &&
        memory['type'] == 'onchip' &&
        next != null) {
      next = _powerOfTwo(next);
    }
  }
  return bases;
}

const _mib = 1 << 20;

/// Onde a primeira memória de dados começa sem `base`: 0x40000000, ou o
/// próximo MiB depois das instruções quando elas passam disso. Null quando o
/// fim das instruções não se sabe.
int? defaultDataBase(Object? document) {
  const start = 0x40000000;
  final bases = instructionBases(document);
  var end = 0;
  for (final (i, memory) in instructionMemories(document).indexed) {
    final size = parseBytes(memory['size']);
    if (bases[i] == null || size == null) return null;
    if (bases[i]! + size > end) end = bases[i]! + size;
  }
  return end <= start ? start : (end + _mib - 1) ~/ _mib * _mib;
}

/// Uma memória no mapa de endereços, com o que o Tools disse ou o que o app
/// calculou do documento.
class MemorySlot {
  const MemorySlot(this.index, this.type, this.base, this.size);

  /// A posição na lista `memory.<side>`.
  final int index;
  final String type;
  final int? base;
  final int? size;

  /// O primeiro endereço depois da memória.
  int? get end => base == null || size == null ? null : base! + size!;
}

/// As memórias de [side], na ordem da lista. Com [resolved] (o `platform show`
/// do que está no arquivo) vale o que o Tools resolveu; sem ele, o que o
/// documento permite calcular. [freeData] dá aos dados o endereço padrão da
/// primeira.
List<MemorySlot> memorySlots(
  Object? document,
  String side, {
  List<ResolvedMemory> resolved = const [],
  bool freeData = false,
}) {
  final from = {
    for (final m in resolved)
      if (m.side == side) m.index: m,
  };
  final bases = memoryBases(document, side, dataDefault: freeData);
  return [
    for (final (i, memory) in memoriesOf(document, side).indexed)
      if (from[i] case final known?)
        MemorySlot(i, known.type, known.base, known.sizeBytes)
      else
        MemorySlot(
          i,
          '${memory['type']}',
          bases[i],
          parseBytes(memory['size']),
        ),
  ];
}

/// Os buracos entre as memórias, em ordem de endereço: o que fica entre o fim
/// de uma e o começo da seguinte no mapa. Uma sem endereço conhecido não conta.
List<ResolvedHole> holesBetween(List<MemorySlot> slots) {
  final known = [
    for (final s in slots)
      if (s.base != null && s.end != null) s,
  ]..sort((a, b) => a.base!.compareTo(b.base!));
  final holes = <ResolvedHole>[];
  var end = known.isEmpty ? 0 : known.first.base!;
  for (final slot in known) {
    if (slot.base! > end) holes.add(ResolvedHole(end, slot.base! - end));
    if (slot.end! > end) end = slot.end!;
  }
  return holes;
}

/// Os papéis das memórias de dados quando o Tools não os disse: `tohost`,
/// `fromhost`, `stdout` e a pilha na de maior endereço, a cache na que a
/// declara e o `fetch` na que o liga.
DataRoles computedDataRoles(Object? document, List<MemorySlot> slots) {
  int? host;
  for (final slot in slots) {
    if (slot.base == null) continue;
    if (host == null || slot.base! >= slots[host].base!) host = slot.index;
  }
  final memories = memoriesOf(document, 'data');
  int? declared(String key) {
    for (final (i, memory) in memories.indexed) {
      final value = memory[key];
      if (value != null && value != false) return i;
    }
    return null;
  }

  return DataRoles({
    'host_words_and_stack': host,
    'cache': declared('cache'),
    'fetch': declared('fetch'),
  });
}

List<int?> instructionBases(Object? document) =>
    memoryBases(document, 'instructions');

/// Os bytes sem memória entre a instrução [index] e a que vem antes dela no
/// mapa; 0 quando ela está colada, ou quando não dá para saber.
int instructionGap(Object? document, int index) {
  final memories = instructionMemories(document);
  final bases = instructionBases(document);
  if (index < 1 || index >= memories.length || bases[index] == null) return 0;
  var end = 0;
  for (var i = 0; i < memories.length; i++) {
    final base = bases[i];
    final size = parseBytes(memories[i]['size']);
    if (i == index || base == null || size == null) continue;
    if (base < bases[index]! && base + size > end) end = base + size;
  }
  return end > 0 && bases[index]! > end ? bases[index]! - end : 0;
}

// ---- o que a placa aceita -------------------------------------------------

/// Os tipos que o lado [side] aceita na placa, na ordem do `describe`; vazio
/// num Tools que não os informa.
List<String> memoryTypes(BoardInfo board, String side) => [
  for (final type
      in board.memorySupport?.side(side).types ?? const <MemoryTypeSupport>[])
    type.type,
];

/// Os tipos que a memória [index] do lado pode ter, num lado com [count]
/// memórias (as de hoje, quando omitido).
List<String> offeredTypes(
  BoardInfo board,
  Object? document,
  String side,
  int index, {
  required bool onchipWithBus,
  int? count,
}) {
  final support = board.memorySupport?.side(side);
  if (support == null) return const [];
  final memories = memoriesOf(document, side);
  final total = count ?? memories.length;
  bool allowed(MemoryTypeSupport type) {
    if (total <= 1) return type.alone;
    if (!type.combined || type.firstOnly && index != 0) return false;
    // Dentro do Core com outras no barramento depende do Tools.
    if (type.type == 'onchip' && side == 'instructions' && !onchipWithBus) {
      return false;
    }
    final max = type.max;
    if (max == null) return true;
    final others = [
      for (final (i, memory) in memories.indexed)
        if (i != index && memory['type'] == type.type) memory,
    ];
    return others.length < max;
  }

  return [
    for (final type in support.types)
      if (allowed(type)) type.type,
  ];
}

/// Se o lado aceita mais uma memória.
bool canAddMemory(
  BoardInfo board,
  Object? document,
  String side, {
  required bool onchipWithBus,
}) {
  final support = board.memorySupport?.side(side);
  final memories = memoriesOf(document, side);
  if (support == null || memories.isEmpty) return false;
  final most = support.maxMemories;
  if (most != null && memories.length >= most) return false;
  final first = support.type(memories.first['type']);
  if (first == null || !first.combined) return false;
  if (first.type == 'onchip' && side == 'instructions' && !onchipWithBus) {
    return false;
  }
  return offeredTypes(
    board,
    document,
    side,
    memories.length,
    onchipWithBus: onchipWithBus,
    count: memories.length + 1,
  ).isNotEmpty;
}

// ---- tamanhos -------------------------------------------------------------

/// Os que usam os recursos internos da FPGA.
const _internal = {'emulated', 'onchip'};

/// Acima disto de blocos de RAM, a FPGA começa com 64K simulados, não 16K.
const _largeBlockRam = 256 * 1024;

num? _memClock(BoardInfo board) {
  final clocks = board.defaults?['clocks'];
  final mem = clocks is Map ? clocks['mem'] : null;
  final mhz = mem is Map ? mem['mhz'] : null;
  return mhz is num ? mhz : null;
}

/// Quanto cabe nos blocos da FPGA, pelos padrões da placa.
int? _blockBytes(BoardInfo board, String side) {
  final memory = board.defaults?['memory'];
  final entry = memory is Map ? memory[side] : null;
  if (entry is Map && entry['type'] == 'emulated') {
    return entry['size_bytes'] as int?;
  }
  final resources = board.json['resources'];
  final ram = resources is Map ? resources['block_ram'] : null;
  if (ram is! Map) return 16 * 1024;
  final total =
      (ram['blocks'] as int? ?? 0) * (ram['bits_per_block'] as int? ?? 0) ~/ 8;
  return total < _largeBlockRam ? 16 * 1024 : 64 * 1024;
}

/// O tamanho com que o lado começa no tipo [type], vindo de [before].
int _sizeFor(
  BoardInfo board,
  String side,
  String type,
  String? before,
  int size,
) {
  if (_internal.contains(type)) {
    if (_internal.contains(before)) return size;
    final limit = _blockBytes(board, side);
    return limit != null && size > limit ? limit : size;
  }
  final capacity = chipBytes(board, type);
  if (capacity == null) return size;
  // Quem sai dos blocos da FPGA para os dados passa a ter o chip.
  final grows = side == 'data' && _internal.contains(before);
  return grows || size > capacity ? capacity : size;
}

/// Uma memória nova depois da primeira. Não tem `base`: o Tools a põe em
/// seguida à anterior. Os dados num chip começam com ele inteiro.
Map<String, dynamic> _newMemory(BoardInfo board, String side, String type) {
  final chip = chipBytes(board, type);
  final size = _internal.contains(type)
      ? 16 * 1024
      : side == 'data' && chip != null
      ? chip
      : 1 << 20;
  return {'type': type, 'size': sizeText(size), 'on_bus': true};
}

// ---- o que a pessoa deixou ------------------------------------------------

/// O que a pessoa escolheu para a cache de [side]: `wanted` (ligada ou
/// desligada, ausente quando ela nunca mexeu e o lado nunca teve um tipo com
/// cache) e `value`, o último valor dela.
Map<String, dynamic> _cacheChoice(PendingDocument pending, String side) =>
    (pending.remembered['cache.$side'] ??= <String, dynamic>{})
        as Map<String, dynamic>;

/// Se a pessoa quer a cache de [side] ligada; null quando não se sabe.
bool? cacheWanted(PendingDocument pending, String side) =>
    _cacheChoice(pending, side)['wanted'] as bool?;

/// O valor com que a cache de [side] volta quando é ligada: o último que a
/// pessoa teve, senão o que o arquivo tinha, e só sem nenhum o padrão.
Map<String, dynamic> cacheValue(PendingDocument pending, String side) {
  final last = _cacheChoice(pending, side)['value'];
  if (last is Map) return deepCopy(last) as Map<String, dynamic>;
  final saved = pending.savedAt(['memory', side]);
  if (saved is List) {
    for (final memory in saved) {
      if (memory is Map && memory['cache'] is Map) {
        return deepCopy(memory['cache']) as Map<String, dynamic>;
      }
    }
  }
  return deepCopy(_defaultCache) as Map<String, dynamic>;
}

/// Se a cache de [side] deve estar ligada quando o lado tem um tipo que a
/// aceita. Sem anotação vale o que o arquivo tinha, nunca o padrão ligado.
bool _cacheIsWanted(PendingDocument pending, String side) {
  final wanted = cacheWanted(pending, side);
  if (wanted != null) return wanted;
  final saved = pending.savedAt(['memory', side]);
  return saved is List && saved.any((m) => m is Map && m['cache'] is Map);
}

void _rememberCache(
  PendingDocument pending,
  String side, {
  required bool wanted,
  Object? value,
}) {
  final choice = _cacheChoice(pending, side);
  choice['wanted'] = wanted;
  if (value is Map) choice['value'] = deepCopy(value);
}

/// Anota a escolha da cache de [side] a partir do que o documento mostra: uma
/// cache presente é "ligada" com o valor dela. Para a cache de um lado que o
/// tipo acabou de tirar, vale o que já estava anotado.
void rememberCache(PendingDocument pending, String side) {
  for (final memory in memoriesOf(pending.current, side)) {
    final cache = memory['cache'];
    if (cache is Map) {
      _rememberCache(pending, side, wanted: true, value: cache);
      return;
    }
  }
}

/// Liga ou desliga a cache de [side] na memória [index]. Desligar guarda o
/// valor; ligar o devolve (o padrão só vale sem nenhum valor anterior).
void setCache(PendingDocument pending, String side, int index, bool enabled) {
  final path = <Object>['memory', side, index, 'cache'];
  final current = valueAt(pending.current, path);
  if (current is Map) rememberCache(pending, side);
  final value = enabled ? cacheValue(pending, side) : null;
  // Voltar ao que o arquivo tem não deixa alteração nenhuma.
  pending.revert(path);
  final now = valueAt(pending.current, path);
  if (enabled) {
    if (!sameValue(now, value)) pending.set(path, value);
  } else if (now != null) {
    pending.delete(path);
  }
  _rememberCache(pending, side, wanted: enabled, value: value);
}

/// A chave de uma memória, por posição e tipo, em `remembered`.
String _slot(String side, int index, Object? type) =>
    'memory.$side.$index.$type';

/// Guarda a memória [memory] como a pessoa a deixou, para quando o tipo dela
/// voltar. A cache tem a anotação própria. Uma memória que divide o chip com
/// o outro lado tem o tamanho decidido pela divisão, que depende do outro
/// lado: ela não é guardada.
void _rememberMemory(
  PendingDocument pending,
  String side,
  int index,
  Map<String, dynamic> memory,
) {
  final key = _slot(side, index, memory['type']);
  if (memory.containsKey('offset')) {
    pending.remembered.remove(key);
    return;
  }
  pending.remembered[key] = (deepCopy(memory) as Map<String, dynamic>)
    ..remove('cache');
}

Map<String, dynamic>? _recalled(
  PendingDocument pending,
  String side,
  int index,
  String type,
) {
  final kept = pending.remembered[_slot(side, index, type)];
  return kept is Map ? deepCopy(kept) as Map<String, dynamic> : null;
}

// ---- edições --------------------------------------------------------------

/// Troca o tipo da memória [index] do lado [side]. Voltar a um tipo que a
/// memória já teve devolve os campos como a pessoa os deixou (tamanho,
/// armazenamento) e, no tipo do arquivo, como o arquivo a tem.
void setMemoryType(
  PendingDocument pending,
  BoardInfo board,
  String side,
  String type, {
  int index = 0,
}) {
  final lists = _copy(pending.current);
  final list = lists[side]!;
  if (index >= list.length || list[index]['type'] == type) return;
  final before = list[index];
  _rememberMemory(pending, side, index, before);
  final saved = pending.savedAt(['memory', side, index]);
  final recalled = _recalled(pending, side, index, type);
  final Map<String, dynamic> next;
  if (recalled != null) {
    next = recalled;
  } else if (saved is Map && saved['type'] == type) {
    next = deepCopy(saved) as Map<String, dynamic>;
  } else if (index > 0) {
    next = _newMemory(board, side, type);
  } else {
    next = deepCopy(before) as Map<String, dynamic>
      ..remove('offset')
      ..['type'] = type;
    final size = parseBytes(before['size']);
    if (size != null) {
      final fit = _sizeFor(board, side, type, '${before['type']}', size);
      if (fit != size) next['size'] = sizeText(fit);
    }
  }
  // O endereço é escolha de quem o deu, não do tipo.
  before.containsKey('base')
      ? next['base'] = before['base']
      : next.remove('base');
  list[index] = next;
  _commit(pending, board, side, lists);
}

/// Mais uma memória no fim do lado, no primeiro tipo que cabe ali.
void addMemory(
  PendingDocument pending,
  BoardInfo board,
  String side, {
  bool onchipWithBus = true,
}) {
  if (!canAddMemory(
    board,
    pending.current,
    side,
    onchipWithBus: onchipWithBus,
  )) {
    return;
  }
  final lists = _copy(pending.current);
  final list = lists[side]!;
  final types = offeredTypes(
    board,
    pending.current,
    side,
    list.length,
    onchipWithBus: onchipWithBus,
    count: list.length + 1,
  );
  final saved = pending.savedAt(['memory', side, list.length]);
  final recalled = _recalled(pending, side, list.length, types.first);
  list.add(
    recalled ??
        (saved is Map && types.contains(saved['type'])
            ? deepCopy(saved) as Map<String, dynamic>
            : _newMemory(board, side, types.first)),
  );
  _commit(pending, board, side, lists);
}

/// Tira a memória [index], que nunca é a primeira. Um endereço escrito nas
/// outras instruções é escolha da pessoa e continua.
void removeMemory(
  PendingDocument pending,
  BoardInfo board,
  String side,
  int index,
) {
  final lists = _copy(pending.current);
  if (index < 1 || index >= lists[side]!.length) return;
  // As memórias seguintes mudam de posição: o que foi lembrado delas não vale.
  final prefix = 'memory.$side.';
  pending.remembered.removeWhere((key, _) {
    final at = key.startsWith(prefix)
        ? int.tryParse(key.substring(prefix.length).split('.').first)
        : null;
    return at != null && at >= index;
  });
  lists[side]!.removeAt(index);
  _commit(pending, board, side, lists);
}

/// Onde a memória simulada ou a de dentro do Core guarda os dados: `lut` nas
/// LUTs da FPGA; null, nos blocos de RAM, não se escreve. Em LUTs ela começa
/// pequena.
void setStorage(
  PendingDocument pending,
  BoardInfo board,
  String side,
  int index,
  String? storage,
) {
  final lists = _copy(pending.current);
  if (index >= lists[side]!.length) return;
  final memory = lists[side]![index];
  if (memory['storage'] == storage) return;
  final saved = pending.savedAt(['memory', side, index]);
  if (storage == null) {
    memory.remove('storage');
    if (saved is Map &&
        saved['type'] == memory['type'] &&
        saved['storage'] == null) {
      memory['size'] = saved['size'];
    }
  } else {
    memory['storage'] = storage;
    final size = parseBytes(memory['size']);
    if (size != null && size > lutBytes) memory['size'] = sizeText(lutBytes);
  }
  _commit(pending, board, side, lists);
}

/// Acerta o que depende do conjunto das memórias depois de um campo mudar: a
/// divisão dos chips, o relógio das memórias externas e o lugar da RAM.
void arrange(PendingDocument pending, BoardInfo board) {
  final lists = _copy(pending.current);
  _normalize(pending, board, lists);
  _write(pending, lists);
  _clock(pending, board);
  pushData(pending);
}

/// Aplica as listas editadas, com a cache no primeiro segmento que a aceita.
void _commit(
  PendingDocument pending,
  BoardInfo board,
  String edited,
  Map<String, List<Map<String, dynamic>>> lists,
) {
  final support = board.memorySupport;
  if (support != null) {
    final before = memoriesOf(pending.current, edited);
    final side = support.side(edited);
    final list = lists[edited]!;
    bool takes(Map<dynamic, dynamic> m) => side.type(m['type'])?.cache ?? false;
    // Anota o que a pessoa tem antes da troca: com a cache ligada, o valor
    // dela; num lado que a aceita e a deixou desligada, o desligado. Um lado
    // sem tipo que a aceite não diz nada, vale o que já estava anotado.
    final shown = before.map((m) => m['cache']).nonNulls.firstOrNull;
    if (shown is Map) {
      _rememberCache(pending, edited, wanted: true, value: shown);
    } else if (before.any(takes)) {
      _rememberCache(pending, edited, wanted: false);
    }
    final at = list.indexWhere(takes);
    for (final memory in list) {
      memory.remove('cache');
    }
    if (at >= 0 && _cacheIsWanted(pending, edited)) {
      list[at]['cache'] = cacheValue(pending, edited);
    }
  }
  _normalize(pending, board, lists);
  _write(pending, lists);
  _clock(pending, board);
  pushData(pending);
}

/// Se os tipos e a quantidade de memórias são os do arquivo.
bool _sameShape(
  PendingDocument pending,
  Map<String, List<Map<String, dynamic>>> lists,
) => memorySides.every((side) {
  final saved = pending.savedAt(['memory', side]);
  if (saved is! List || saved.length != lists[side]!.length) return false;
  return [
    for (final (i, memory) in lists[side]!.indexed)
      saved[i] is Map && (saved[i] as Map)['type'] == memory['type'],
  ].every((same) => same);
});

/// Deixa em cada memória só o que o tipo e a posição dela aceitam.
void _normalize(
  PendingDocument pending,
  BoardInfo board,
  Map<String, List<Map<String, dynamic>>> lists,
) {
  final sameShape = _sameShape(pending, lists);
  final shared = board.memorySupport?.sharedChips ?? const <String>[];
  for (final side in memorySides) {
    for (final (i, memory) in lists[side]!.indexed) {
      final type = memory['type'];
      final saved = pending.savedAt(['memory', side, i]);
      final savedHere = saved is Map && saved['type'] == type ? saved : null;
      // O Tools quer `on_bus` nos dois lados ou em nenhum.
      if (!sameShape) {
        memory['on_bus'] = type != 'onchip';
      } else if (savedHere != null) {
        savedHere.containsKey('on_bus')
            ? memory['on_bus'] = savedHere['on_bus']
            : memory.remove('on_bus');
      }
      if (type != 'emulated') {
        for (final field in const ['latency', 'sector_bytes']) {
          memory.remove(field);
        }
      }
      // O armazenamento em LUTs vale só na simulada e na de dentro do Core.
      if (type != 'emulated' && type != 'onchip') memory.remove('storage');
      if (side == 'data') {
        memory.remove('sector_bytes');
        if (i > 0) {
          memory.remove('fetch');
          // Sem `data_free_base` os dados são contíguos: só a primeira diz
          // onde começa. Com ele o endereço escrito é escolha de quem o deu.
          if (!sameShape && !pending.freeDataBase) memory.remove('base');
        } else if (type == 'onchip' && lists[side]!.length == 1) {
          // A RAM lida direto pelo núcleo não é alcançada pela busca.
          memory.remove('fetch');
        }
      }
      if (!shared.contains(type)) memory.remove('offset');
    }
  }
  _splits(pending, board, lists);
}

/// Escreve as listas no pedido: só vai ao Tools o que difere do arquivo.
void _write(
  PendingDocument pending,
  Map<String, List<Map<String, dynamic>>> lists,
) {
  void diff(
    List<Object> path,
    Map<dynamic, dynamic> from,
    Map<dynamic, dynamic> to,
  ) {
    for (final key in from.keys) {
      if (!to.containsKey(key)) pending.delete([...path, '$key']);
    }
    for (final entry in to.entries) {
      final key = '${entry.key}';
      final old = from[key];
      if (!from.containsKey(key)) {
        pending.set([...path, key], entry.value);
      } else if (old is Map && entry.value is Map) {
        diff([...path, key], old, entry.value as Map);
      } else if (!sameValue(old, entry.value)) {
        pending.set([...path, key], entry.value);
      }
    }
  }

  for (final side in memorySides) {
    final path = <Object>['memory', side];
    if (pending.savedAt(path) is! List) continue;
    pending.revert(path);
    final saved = pending.savedAt(path)! as List;
    final list = lists[side]!;
    for (final (i, memory) in list.indexed) {
      i < saved.length && saved[i] is Map
          ? diff([...path, i], saved[i] as Map, memory)
          : pending.set([...path, i], memory);
    }
    for (var i = saved.length - 1; i >= list.length; i--) {
      pending.delete([...path, i]);
    }
  }
}

/// O relógio das memórias externas só vai no pedido quando os chips em uso
/// mudam.
void _clock(PendingDocument pending, BoardInfo board) {
  const path = <Object>['clocks', 'mem'];
  Set<Object?> chips(Object? Function(String side) list) => {
    for (final side in memorySides)
      if (list(side) case final List<dynamic> memories)
        for (final memory in memories)
          if (memory is Map && _boardChip.containsKey(memory['type']))
            memory['type'],
  };

  final now = chips((side) => valueAt(pending.current, ['memory', side]));
  final file = chips((side) => pending.savedAt(['memory', side]));
  pending.revert(path);
  if (now.length == file.length && now.containsAll(file)) return;
  if (now.isEmpty) {
    pending.delete(path);
    return;
  }
  final clock =
      pending.savedAt(path) ??
      (_memClock(board) == null ? null : {'mhz': _memClock(board)});
  if (clock != null) pending.force(path, clock);
}

/// A base da RAM que o app empurrou, para poder devolvê-la.
final _pushed = Expando<String>();

/// A base que o app deu à RAM; null quando ela está onde a pessoa a pôs.
String? pushedBase(PendingDocument pending) => _pushed[pending];

/// Todas as instruções ficam antes dos dados: a RAM que ficaria por baixo
/// delas vai para depois, e volta quando o lugar dela fica livre.
void pushData(PendingDocument pending) {
  const path = <Object>['memory', 'data', 0, 'base'];
  final pushed = _pushed[pending];
  if (pushed != null && valueAt(pending.current, path) == pushed) {
    pending.revert(path);
    _pushed[pending] = null;
  }
  final ram = parseBytes(valueAt(pending.current, path));
  if (ram == null) return;
  var end = 0;
  final bases = instructionBases(pending.current);
  for (final (i, memory) in instructionMemories(pending.current).indexed) {
    final base = bases[i];
    final size = parseBytes(memory['size']);
    if (base == null || size == null) return;
    if (base + size > end) end = base + size;
  }
  if (end <= ram) return;
  var total = 0;
  for (final memory in memoriesOf(pending.current, 'data')) {
    final size = parseBytes(memory['size']);
    if (size == null) return;
    total += size;
  }
  final step = _powerOfTwo(total);
  final next = addressText((end + step - 1) ~/ step * step);
  pending.set(path, next);
  _pushed[pending] = next;
}

// ---- um chip dividido entre os dois lados ---------------------------------

/// Um chip dividido entre instruções e dados, como o documento o diz. O app
/// escreve os dados no começo do chip e as instruções no topo dele, como a
/// plataforma do DOOM: assim os dois somados são o chip, menos o começo da
/// parte das instruções que corresponde ao que vem antes no mapa.
class ChipSplit {
  ChipSplit({
    required this.type,
    required this.chip,
    required this.index,
    required this.dataIndex,
    required this.base,
    this.size,
    this.offset,
    this.data,
    this.dataOffset,
  });

  /// O `type` dividido: `sdram` ou `sram`.
  final String type;

  /// Os bytes do chip.
  final int chip;

  /// A memória de instruções e a de dados que estão no chip.
  final int index;
  final int dataIndex;

  /// Onde a de instruções começa no mapa.
  final int base;

  /// O que o documento diz hoje, em bytes; null quando não está escrito.
  final int? size;
  final int? offset;
  final int? data;
  final int? dataOffset;

  /// A parte do chip das instruções quando a divisão é a do app: os dados no
  /// byte 0, as instruções até o fim do chip. Null numa divisão escrita à mão.
  int? get share {
    final (size, offset, data) = (this.size, this.offset, this.data);
    if (size == null || offset == null || data == null || dataOffset != 0) {
      return null;
    }
    final part = chip - data;
    return offset + size == chip && offset - data == _unused(base, part)
        ? part
        : null;
  }
}

/// Quanto do começo de uma parte de [part] bytes não é usado por uma memória
/// que começa em [base]: assim o endereço no chip sai sem um somador.
int _unused(int base, int part) {
  final low = base % _powerOfTwo(part);
  return low < part ? low : 0;
}

/// Quanto o programa tem quando a parte das instruções é de [part] bytes.
int instructionBytes(ChipSplit split, int part) =>
    part - _unused(split.base, part);

ChipSplit? _splitOf(Object? document, BoardInfo board, String type) {
  final chip = chipBytes(board, type);
  final at = instructionMemories(document).indexWhere((m) => m['type'] == type);
  final dataAt = memoriesOf(
    document,
    'data',
  ).indexWhere((m) => m['type'] == type);
  if (chip == null || at < 0 || dataAt < 0) return null;
  final base = instructionBases(document)[at];
  if (base == null) return null;
  final instruction = instructionMemories(document)[at];
  final data = memoriesOf(document, 'data')[dataAt];
  return ChipSplit(
    type: type,
    chip: chip,
    index: at,
    dataIndex: dataAt,
    base: base,
    size: parseBytes(instruction['size']),
    offset: parseBytes(instruction['offset']),
    data: parseBytes(data['size']),
    dataOffset: parseBytes(data['offset']),
  );
}

/// Os chips da placa que o documento divide entre os dois lados.
List<ChipSplit> chipSplits(Object? document, BoardInfo board) => [
  for (final type in board.memorySupport?.sharedChips ?? const <String>[])
    ?_splitOf(document, board, type),
];

/// Por que as instruções não podem ficar com [part] bytes do chip, ou null.
String? splitShareProblem(ChipSplit split, int part) {
  if (part % 4096 != 0) return 'Use um múltiplo de 4K.';
  if (part >= split.chip || instructionBytes(split, part) < 4096) {
    return 'Não cabe: cada lado precisa de uma parte do chip.';
  }
  return null;
}

/// A parte com que uma divisão nova começa: o bastante para o tamanho que as
/// instruções já tinham, e no mínimo um dezesseis avos do chip.
int _defaultShare(ChipSplit split) {
  final needed = (split.size ?? 0) + split.base % split.chip;
  final least = split.chip ~/ 16;
  final part = _powerOfTwo(needed > least ? needed : least);
  return part > split.chip ~/ 2 ? split.chip ~/ 2 : part;
}

void _give(
  ChipSplit split,
  Map<String, List<Map<String, dynamic>>> lists,
  int part,
) {
  if (splitShareProblem(split, part) != null) return;
  final size = instructionBytes(split, part);
  lists['instructions']![split.index]
    ..['offset'] = addressText(split.chip - size)
    ..['size'] = sizeText(size);
  lists['data']![split.dataIndex]
    ..['offset'] = 0
    ..['size'] = sizeText(split.chip - part);
}

/// Mantém os `offset` dos chips divididos de acordo com as memórias de hoje.
void _splits(
  PendingDocument pending,
  BoardInfo board,
  Map<String, List<Map<String, dynamic>>> lists,
) {
  final document = {
    'memory': {...pending.current['memory'] as Map, ...lists},
  };
  for (final type in board.memorySupport?.sharedChips ?? const <String>[]) {
    final split = _splitOf(document, board, type);
    if (split != null) {
      if (split.offset == null || split.dataOffset == null) {
        _give(split, lists, _defaultShare(split));
      } else if (split.dataOffset == 0 &&
          split.size != null &&
          split.share == null &&
          split.offset! + split.size! == split.chip) {
        // A memória mudou de endereço: a parte é a mesma, o começo acompanha.
        // Uma divisão escrita à mão de outro jeito não se refaz.
        _give(split, lists, split.chip - (split.data ?? 0));
      }
      continue;
    }
    // Sem o par, o `offset` que o app pôs sai; o do arquivo fica.
    for (final side in memorySides) {
      for (final (i, memory) in lists[side]!.indexed) {
        if (memory['type'] != type || memory['offset'] == null) continue;
        final saved = pending.savedAt(['memory', side, i]);
        final same = saved is Map && saved['type'] == type;
        if (same && saved['offset'] != null) continue;
        memory.remove('offset');
        // Sem instruções no chip, os dados voltam a ter o que tinham.
        if (side != 'data') continue;
        final chip = chipBytes(board, type);
        if (same) {
          memory['size'] = saved['size'];
        } else if (chip != null) {
          memory['size'] = sizeText(chip);
        }
      }
    }
  }
}

/// Dá às instruções [part] bytes do topo do chip [type] e o resto aos dados.
/// Um valor que não vale não muda nada.
void setChipShare(
  PendingDocument pending,
  BoardInfo board,
  String type,
  int part,
) {
  final split = _splitOf(pending.current, board, type);
  if (split == null || splitShareProblem(split, part) != null) return;
  final lists = _copy(pending.current);
  _give(split, lists, part);
  _write(pending, lists);
  _clock(pending, board);
  pushData(pending);
}

// ---- os padrões de um projeto novo ----------------------------------------

/// O tamanho da BOOT_MEMORY com que um projeto novo começa.
const defaultBootSize = '2K';

/// Onde a primeira memória de instruções começa colada na BOOT de [boot]
/// bytes: com os bancos A/B ela começa no próximo setor de 4K.
int gluedInstructionBase(int boot, {required bool banked}) =>
    banked && boot < 4096 ? 4096 : boot;

/// O tamanho, igual nos dois lados, das memórias dentro do Core com que um
/// projeto novo começa: pequeno o bastante para qualquer placa, um quarto dos
/// blocos de RAM dela no máximo, sem passar de 32K.
int _smallBytes(BoardInfo board) {
  final resources = board.json['resources'];
  final ram = resources is Map ? resources['block_ram'] : null;
  final total = ram is Map
      ? (ram['blocks'] as int? ?? 0) * (ram['bits_per_block'] as int? ?? 0) ~/ 8
      : 0;
  if (total == 0) return 16 * 1024;
  var bytes = 32 * 1024;
  while (bytes > 4096 && bytes * 4 > total) {
    bytes >>= 1;
  }
  return bytes;
}

/// Põe nas alterações de um projeto recém-criado os padrões da página de
/// memória: BOOT_MEMORY de 2K, instruções e dados em RAM interna do Core (em
/// blocos de RAM), caches desligadas e bancos A/B como o Tools os criou
/// (ligados). Só um projeto novo passa por aqui: um aberto de arquivo nunca
/// muda por conta própria.
void applyNewProjectDefaults(PendingDocument pending, BoardInfo board) {
  final support = board.memorySupport;
  if (support == null) return;
  const bootSize = <Object>['memory', 'boot', 'size'];
  if (valueAt(pending.current, bootSize) != null) {
    pending.set(bootSize, defaultBootSize);
  }
  final boot = parseBytes(valueAt(pending.current, bootSize));
  final banked = valueAt(pending.current, ['instr_banks', 'banks']) != null;
  final bytes = _smallBytes(board);
  for (final side in memorySides) {
    // A cache começa desligada, e o valor do Tools fica para quando ligar.
    final memories = memoriesOf(pending.current, side);
    final cached = memories.indexWhere((m) => m['cache'] is Map);
    if (cached >= 0) {
      rememberCache(pending, side);
      pending.delete(['memory', side, cached, 'cache']);
    }
    _rememberCache(pending, side, wanted: false);
    final onchip = support.side(side).type('onchip');
    final lists = _copy(pending.current);
    final list = lists[side]!;
    if (list.isEmpty || onchip == null || !onchip.alone) {
      _commit(pending, board, side, lists);
      continue;
    }
    final first = list.first;
    final base = side == 'instructions' && boot != null
        ? addressText(gluedInstructionBase(boot, banked: banked))
        : first['base'];
    list
      ..clear()
      ..add({
        'type': 'onchip',
        'size': sizeText(bytes),
        'base': ?base,
        'on_bus': false,
      });
    _commit(pending, board, side, lists);
  }
  for (final side in memorySides) {
    _rememberCache(pending, side, wanted: false);
  }
}
