/// Os tipos de memória que cada placa oferece, a mudança mínima para trocar o
/// de uma memória e as várias memórias de instrução. Conferido no Tools 1.57.0
/// com `platform apply --generate`; quem decide se o resultado vale continua
/// sendo o Tools.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'tools/changes.dart';
import 'tools/models.dart';

const memorySides = ['instructions', 'data'];

/// A versão do Tools que aceita várias memórias de instrução.
const severalMemoriesTools = '1.57.0';

/// Os tipos que ficam fora da FPGA e pedem o relógio `clocks.mem`.
const _devices = {'flash', 'sdram', 'sram'};

/// Os tipos que podem dividir o lado das instruções com outras memórias.
const _severalTypes = {'emulated', 'flash', 'sdram'};

/// Os chips que existem uma vez só na placa.
const _oneChip = {'flash', 'sdram'};

const _instructions = <Object>['memory', 'instructions'];

/// Se dá para ter várias memórias de instrução num projeto, e o que falta.
enum SeveralMemories { supported, oldTools, oldBase }

/// Se [version] é [minimum] ou mais nova; false para o que não é versão.
bool versionAtLeast(String version, String minimum) {
  List<int>? parts(String text) {
    final found = RegExp(r'^(\d+)\.(\d+)\.(\d+)').firstMatch(text);
    if (found == null) return null;
    return [for (var i = 1; i <= 3; i++) int.parse(found[i]!)];
  }

  final has = parts(version);
  if (has == null) return false;
  final needs = parts(minimum)!;
  for (var i = 0; i < 3; i++) {
    if (has[i] != needs[i]) return has[i] > needs[i];
  }
  return true;
}

/// O Tools diz a versão em cada resposta, e o [decoder] é o
/// `mem_range_decoder` na cópia da Platform que o projeto compila.
SeveralMemories severalMemories(String toolsVersion, {required bool decoder}) =>
    !versionAtLeast(toolsVersion, severalMemoriesTools)
    ? SeveralMemories.oldTools
    : decoder
    ? SeveralMemories.supported
    : SeveralMemories.oldBase;

/// Os que usam os blocos de RAM da FPGA.
const _blocks = {'emulated', 'onchip'};

/// Acima disto de blocos de RAM, a FPGA começa com 64K simulados, não 16K.
const _largeBlockRam = 256 * 1024;

num? _memClock(BoardInfo board) {
  final clocks = board.defaults?['clocks'];
  final mem = clocks is Map ? clocks['mem'] : null;
  final mhz = mem is Map ? mem['mhz'] : null;
  return mhz is num ? mhz : null;
}

/// Os tipos do lado [side] na placa: os blocos da FPGA valem em todas, e uma
/// memória externa precisa do chip e do relógio dele.
List<String> memoryTypes(BoardInfo board, String side) {
  final clock = _memClock(board) != null;
  bool has(String chip) => clock && board.memories.containsKey(chip);
  return [
    'emulated',
    'onchip',
    if (side == 'instructions' && has('nor')) 'flash',
    if (has('sdram')) 'sdram',
    if (side == 'data' && has('sram')) 'sram',
  ];
}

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

/// O nome do chip do `board.memories` de um `type` do `platform.yaml`.
const _boardChip = {'flash': 'nor', 'sdram': 'sdram', 'sram': 'sram'};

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
  if (_blocks.contains(type)) {
    if (_blocks.contains(before)) return size;
    final limit = _blockBytes(board, side);
    return limit != null && size > limit ? limit : size;
  }
  final capacity = chipBytes(board, type);
  if (capacity == null) return size;
  // Quem sai dos blocos da FPGA para os dados passa a ter o chip.
  final grows = side == 'data' && _blocks.contains(before);
  return grows || size > capacity ? capacity : size;
}

/// Onde a memória simulada guarda os dados: `lut` nas LUTs da FPGA; null,
/// nos blocos de RAM, não se escreve.
void setStorage(
  PendingDocument pending,
  String side,
  int index,
  String? storage,
) {
  final path = <Object>['memory', side, index, 'storage'];
  pending.revert(path);
  storage == null ? pending.delete(path) : pending.set(path, storage);
}

/// Troca o tipo da memória do lado [side]. Voltar ao tipo salvo desfaz o que
/// a troca tinha mudado.
void setMemoryType(
  PendingDocument pending,
  BoardInfo board,
  String side,
  String type,
) {
  List<Object> path(String of, String field) => ['memory', of, 0, field];
  Object? current(String of, String field) =>
      valueAt(pending.current, path(of, field));

  final types = {for (final s in memorySides) s: '${current(s, 'type')}'};
  if (types[side] == type) return;
  types[side] = type;
  final other = memorySides.firstWhere((s) => s != side);
  // Um tamanho que veio da divisão da SDRAM não é escolha para guardar.
  final otherSize = sdramSplit(pending.current, board) == null
      ? current(other, 'size')
      : null;

  for (final s in memorySides) {
    if (current(s, 'type') == 'onchip') pending.revert(path(s, 'cache'));
    for (final field in const [
      'type',
      'on_bus',
      'latency',
      'sector_bytes',
      'storage',
      'offset',
      'fetch',
      'size',
    ]) {
      pending.revert(path(s, field));
    }
  }
  pending.revert(['clocks', 'mem']);

  String? saved(String of) => pending.savedAt(path(of, 'type'))?.toString();
  final changed = memorySides.any((s) => types[s] != saved(s));
  final several = instructionMemories(pending.current).length > 1;
  if (changed) {
    for (final s in memorySides) {
      final to = types[s]!;
      // O Tools quer `on_bus` nos dois lados ou em nenhum.
      pending.set(path(s, 'on_bus'), to != 'onchip');
      if (to == saved(s)) continue;
      pending.set(path(s, 'type'), to);
      if (to != 'emulated') {
        pending
          ..delete(path(s, 'latency'))
          ..delete(path(s, 'sector_bytes'))
          ..delete(path(s, 'storage'));
      }
      if (to != 'sdram') {
        pending
          ..delete(path(s, 'offset'))
          ..delete(path(s, 'fetch'));
      }
      if (to == 'onchip') pending.delete(path(s, 'cache'));
      final size = parseBytes(current(s, 'size'));
      if (size == null) continue;
      final fit = _sizeFor(board, s, to, saved(s), size);
      if (fit != size) pending.set(path(s, 'size'), sizeText(fit));
    }
  }
  // O tamanho que a pessoa deu ao outro lado continua valendo.
  if (types[other] == saved(other) && otherSize != null) {
    pending.set(path(other, 'size'), otherSize);
  }
  if (changed) {
    settleSdram(pending, board);
    _clock(pending, board, types);
  }
  // As outras memórias de instrução também contam para o chip e o relógio.
  if (several) _settle(pending, board);
}

/// As memórias de instruções do documento, na ordem dos endereços.
List<Map<dynamic, dynamic>> instructionMemories(Object? document) {
  final list = valueAt(document, _instructions);
  return [
    if (list is List)
      for (final memory in list)
        if (memory is Map) memory,
  ];
}

/// Onde cada memória de instruções começa. Sem `base`, a primeira começa onde
/// a BOOT_MEMORY termina e as outras onde a anterior termina; null quando um
/// valor é uma expressão.
List<int?> instructionBases(Object? document) {
  final start = parseBytes(valueAt(document, ['memory', 'boot', 'base']));
  final boot = parseBytes(valueAt(document, ['memory', 'boot', 'size']));
  var next = start == null || boot == null ? null : start + boot;
  final bases = <int?>[];
  for (final memory in instructionMemories(document)) {
    final base = memory['base'] == null ? next : parseBytes(memory['base']);
    final size = parseBytes(memory['size']);
    bases.add(base);
    next = base == null || size == null ? null : base + size;
  }
  return bases;
}

/// Os tipos da memória de instruções [index] quando há mais de uma: sem o
/// acesso direto do núcleo, e cada chip numa memória só.
List<String> instructionTypes(BoardInfo board, Object? document, int index) {
  final taken = {
    for (final (i, memory) in instructionMemories(document).indexed)
      if (i != index && _oneChip.contains(memory['type'])) '${memory['type']}',
  };
  return [
    for (final type in memoryTypes(board, 'instructions'))
      if (_severalTypes.contains(type) && !taken.contains(type)) type,
  ];
}

/// Se o projeto aceita mais uma memória: todas ficam no barramento, e o Tools
/// quer os dois lados nele.
bool canAddInstructionMemory(Object? document) {
  final first = instructionMemories(document).firstOrNull;
  return first != null &&
      _severalTypes.contains(first['type']) &&
      valueAt(document, ['memory', 'data', 0, 'type']) != 'onchip';
}

/// Uma memória nova depois da primeira, no tipo [type]. Não tem `base`: o
/// Tools a põe em seguida à anterior.
Map<String, dynamic> _newMemory(String type) => {
  'type': type,
  'size': type == 'emulated' ? '16K' : '1M',
  'on_bus': true,
};

List<Object?> _tail(Object? document) => [
  for (final memory in instructionMemories(document).skip(1)) deepCopy(memory),
];

void addInstructionMemory(PendingDocument pending, BoardInfo board) {
  pending.setTail(_instructions, 1, [
    ..._tail(pending.current),
    _newMemory('emulated'),
  ]);
  _settle(pending, board);
}

/// Tira a memória [index], que nunca é a primeira. Um endereço escrito nas
/// outras é escolha da pessoa e continua.
void removeInstructionMemory(
  PendingDocument pending,
  BoardInfo board,
  int index,
) {
  if (index < 1) return;
  final tail = _tail(pending.current)..removeAt(index - 1);
  pending.setTail(_instructions, 1, tail);
  _settle(pending, board);
}

/// Troca o tipo de uma memória de instruções depois da primeira.
void setInstructionType(
  PendingDocument pending,
  BoardInfo board,
  int index,
  String type,
) {
  final tail = _tail(pending.current);
  final before = tail[index - 1]! as Map;
  if (before['type'] == type) return;
  final saved = pending.savedAt([..._instructions, index]);
  tail[index - 1] = saved is Map && saved['type'] == type
      ? deepCopy(saved)
      : {
          ..._newMemory(type),
          if (before['base'] != null) 'base': before['base'],
        };
  pending.setTail(_instructions, 1, tail);
  _settle(pending, board);
}

/// Acerta o que depende do conjunto das memórias: o barramento, a divisão da
/// SDRAM, o relógio das memórias externas e a cache de instruções.
void _settle(PendingDocument pending, BoardInfo board) {
  const first = <Object>['memory', 'instructions', 0];
  const data = <Object>['memory', 'data', 0];
  Object? now(List<Object> of, String field) =>
      valueAt(pending.current, [...of, field]);
  Object? saved(List<Object> of, String field) =>
      pending.savedAt([...of, field]);

  final several = instructionMemories(pending.current).length > 1;
  final typesKept = [
    first,
    data,
  ].every((side) => now(side, 'type') == saved(side, 'type'));
  for (final side in const [first, data]) {
    if (several && now(side, 'on_bus') != true) {
      pending.set([...side, 'on_bus'], true);
    } else if (!several && typesKept && saved(side, 'on_bus') == null) {
      pending.revert([...side, 'on_bus']);
    }
  }

  // Só a memória dividida com os dados tem `offset` posto pelo app.
  final memories = instructionMemories(pending.current);
  final at = memories.indexWhere((m) => m['type'] == 'sdram');
  final share = at >= 0 && now(data, 'type') == 'sdram';

  final tail = _tail(pending.current);
  for (var i = 1; i < memories.length; i++) {
    final memory = tail[i - 1]! as Map;
    final before = pending.savedAt([..._instructions, i]);
    // Um `offset` que veio do arquivo é escolha de quem o escreveu.
    final kept =
        before is Map &&
        before['type'] == memory['type'] &&
        before['offset'] != null &&
        before['offset'] == memory['offset'];
    if (!kept && !(share && i == at)) memory.remove('offset');
  }
  pending.setTail(_instructions, 1, tail);
  if (!(share && at == 0) && saved(first, 'offset') == null) {
    pending.revert([...first, 'offset']);
  }

  settleSdram(pending, board);

  // O relógio só vai no pedido quando os chips em uso mudam, ou quando a
  // O relógio só vai no pedido quando os chips em uso mudam, ou quando a
  // regra do próprio Tools mudaria de ideia e o tiraria de uma memória.
  const clock = <Object>['clocks', 'mem'];
  ({Set<Object?> chips, bool derived}) clocking(
    Object? instructions,
    Object? dataType,
  ) {
    final types = [
      if (instructions is List)
        for (final memory in instructions)
          if (memory is Map) memory['type'],
    ];
    return (
      chips: {...types, dataType}.intersection(_devices),
      derived:
          dataType == 'sdram' ||
          types.length > 1 && types.any(_oneChip.contains),
    );
  }

  final current = clocking(
    valueAt(pending.current, _instructions),
    now(data, 'type'),
  );
  final file = clocking(pending.savedAt(_instructions), saved(data, 'type'));
  pending.revert(clock);
  final same =
      current.derived == file.derived &&
      current.chips.length == file.chips.length &&
      current.chips.containsAll(file.chips);
  if (!same) {
    if (current.chips.isNotEmpty) {
      pending.force(clock, pending.savedAt(clock) ?? {'mhz': _memClock(board)});
    } else {
      pending.delete(clock);
    }
  }

  // Entre várias, a busca na SDRAM só funciona com a cache.
  if (several && at >= 0 && now(first, 'cache') is! Map) {
    pending.set([
      ...first,
      'cache',
    ], saved(first, 'cache') ?? {'size_bits': 32768});
  }
}

String _addressText(int value) =>
    '0x${value.toRadixString(16).toUpperCase().padLeft(8, '0')}';

/// A SDRAM dividida entre instruções e dados, como o documento a diz. O app
/// escreve os dados no começo do chip e as instruções no topo dele, como a
/// plataforma do DOOM: assim os dois somados são o chip, menos o começo da
/// parte das instruções que corresponde à BOOT_MEMORY.
class SdramSplit {
  SdramSplit({
    required this.chip,
    required this.index,
    required this.base,
    this.size,
    this.offset,
    this.data,
    this.dataOffset,
  });

  /// Os bytes do chip.
  final int chip;

  /// A memória de instruções que está na SDRAM, e onde ela começa no mapa.
  final int index;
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

/// O menor múltiplo em potência de dois que cobre [bytes].
int _powerOfTwo(int bytes) {
  var power = 4096;
  while (power < bytes) {
    power <<= 1;
  }
  return power;
}

/// Quanto do começo de uma parte de [part] bytes não é usado por uma memória
/// que começa em [base]: assim o endereço no chip sai sem um somador.
int _unused(int base, int part) {
  final low = base % _powerOfTwo(part);
  return low < part ? low : 0;
}

/// Quanto o programa tem quando a parte das instruções é de [part] bytes.
int instructionBytes(SdramSplit split, int part) =>
    part - _unused(split.base, part);

/// A divisão da SDRAM do documento; null quando instruções e dados não estão
/// os dois nela.
SdramSplit? sdramSplit(Object? document, BoardInfo board) {
  final chip = chipBytes(board, 'sdram');
  final memories = instructionMemories(document);
  final at = memories.indexWhere((m) => m['type'] == 'sdram');
  final data = valueAt(document, ['memory', 'data', 0]);
  if (chip == null || at < 0 || data is! Map || data['type'] != 'sdram') {
    return null;
  }
  final base = instructionBases(document)[at];
  if (base == null) return null;
  return SdramSplit(
    chip: chip,
    index: at,
    base: base,
    size: parseBytes(memories[at]['size']),
    offset: parseBytes(memories[at]['offset']),
    data: parseBytes(data['size']),
    dataOffset: parseBytes(data['offset']),
  );
}

/// Por que as instruções não podem ficar com [part] bytes do chip, ou null.
String? sdramShareProblem(SdramSplit split, int part) {
  if (part % 4096 != 0) return 'Use um múltiplo de 4K.';
  if (part >= split.chip || instructionBytes(split, part) < 4096) {
    return 'Não cabe: cada lado precisa de uma parte do chip.';
  }
  return null;
}

/// Dá às instruções [part] bytes do topo do chip e o resto aos dados. Um valor
/// que não vale não muda nada.
void setSdramShare(PendingDocument pending, BoardInfo board, int part) {
  final split = sdramSplit(pending.current, board);
  if (split == null || sdramShareProblem(split, part) != null) return;
  final size = instructionBytes(split, part);
  final instruction = <Object>['memory', 'instructions', split.index];
  const data = <Object>['memory', 'data', 0];
  pending
    ..set([...instruction, 'offset'], _addressText(split.chip - size))
    ..set([...instruction, 'size'], sizeText(size))
    ..set([...data, 'offset'], 0)
    ..set([...data, 'size'], sizeText(split.chip - part));
}

/// A parte com que uma divisão nova começa: o bastante para o tamanho que as
/// instruções já tinham, e no mínimo um dezesseis avos do chip.
int _defaultShare(SdramSplit split) {
  final needed = (split.size ?? 0) + split.base % split.chip;
  final least = split.chip ~/ 16;
  final part = _powerOfTwo(needed > least ? needed : least);
  return part > split.chip ~/ 2 ? split.chip ~/ 2 : part;
}

/// Mantém a divisão da SDRAM de acordo com as memórias de hoje.
void settleSdram(PendingDocument pending, BoardInfo board) {
  const data = <Object>['memory', 'data', 0];
  final split = sdramSplit(pending.current, board);
  if (split != null) {
    if (split.offset == null || split.dataOffset == null) {
      setSdramShare(pending, board, _defaultShare(split));
    } else if (split.dataOffset == 0 &&
        split.size != null &&
        split.share == null &&
        split.offset! + split.size! == split.chip) {
      // A memória mudou de endereço: a parte é a mesma, o começo acompanha.
      // Uma divisão escrita à mão de outro jeito não se refaz.
      setSdramShare(pending, board, split.chip - (split.data ?? 0));
    }
    return;
  }
  final inChip = instructionMemories(pending.current)
      .any((m) => m['type'] == 'sdram');
  if (!inChip &&
      pending.savedAt([...data, 'offset']) == null &&
      valueAt(pending.current, [...data, 'offset']) != null) {
    // Sem instruções no chip, os dados voltam a ter o que tinham.
    pending.revert([...data, 'offset']);
    if (valueAt(pending.current, [...data, 'type']) ==
        pending.savedAt([...data, 'type'])) {
      pending.revert([...data, 'size']);
    }
  }
}

/// O Tools só acompanha o relógio da SDRAM de dados; aqui ele vai explícito
/// para qualquer memória externa, o que desliga essa derivação.
void _clock(
  PendingDocument pending,
  BoardInfo board,
  Map<String, String> types,
) {
  const path = <Object>['clocks', 'mem'];
  if (!types.values.any(_devices.contains)) {
    pending.delete(path);
    return;
  }
  pending.force(path, pending.savedAt(path) ?? {'mhz': _memClock(board)});
}
