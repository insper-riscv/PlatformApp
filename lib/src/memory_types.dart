/// Os tipos de memória que cada placa oferece e a mudança mínima para trocar
/// o de um lado. Conferido no Tools 1.56.0 com `platform apply --generate`;
/// quem decide se o resultado vale continua sendo o Tools.
library;

import 'tools/changes.dart';
import 'tools/models.dart';

const memorySides = ['instructions', 'data'];

/// Os tipos que ficam fora da FPGA e pedem o relógio `clocks.mem`.
const _devices = {'flash', 'sdram', 'sram'};

/// Os que usam os blocos de RAM da FPGA.
const _blocks = {'emulated', 'onchip'};

/// O que o `new-project` não diz e o tipo novo precisa para começar.
const _sramBytes = 1 << 20;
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

String _sizeText(int bytes) => bytes % (1 << 20) == 0
    ? '${bytes >> 20}M'
    : bytes % 1024 == 0
    ? '${bytes >> 10}K'
    : '$bytes';

int? _chipBytes(BoardInfo board, String chip) {
  final memory = board.memories[chip];
  final bytes = memory is Map ? memory['bytes'] : null;
  return bytes is int ? bytes : null;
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
  final capacity = switch (type) {
    'sdram' => _chipBytes(board, 'sdram'),
    'sram' => _chipBytes(board, 'sram') ?? _sramBytes,
    _ => null,
  };
  if (capacity == null) return size;
  // Quem sai dos blocos da FPGA para os dados passa a ter o chip.
  final grows = side == 'data' && _blocks.contains(before);
  return grows || size > capacity ? capacity : size;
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
  final otherSize = current(other, 'size');

  for (final s in memorySides) {
    if (current(s, 'type') == 'onchip') pending.revert(path(s, 'cache'));
    for (final field in const [
      'type',
      'on_bus',
      'latency',
      'sector_bytes',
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
          ..delete(path(s, 'sector_bytes'));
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
      if (fit != size) pending.set(path(s, 'size'), _sizeText(fit));
    }
  }
  // O tamanho que a pessoa deu ao outro lado continua valendo.
  if (types[other] == saved(other) && otherSize != null) {
    pending.set(path(other, 'size'), otherSize);
  }
  if (!changed) return;
  _shareSdram(pending, board, types);
  _clock(pending, board, types);
}

/// As duas memórias na mesma SDRAM: cada uma diz onde começa no chip, e o
/// chip é dividido ao meio.
void _shareSdram(
  PendingDocument pending,
  BoardInfo board,
  Map<String, String> types,
) {
  if (types.values.any((t) => t != 'sdram')) return;
  final chip = _chipBytes(board, 'sdram');
  final base = valueAt(pending.current, ['memory', 'instructions', 0, 'base']);
  final start = parseBytes(base);
  if (chip == null || base == null || start == null) return;
  final half = chip ~/ 2;
  void limit(String side, int to) {
    final path = <Object>['memory', side, 0, 'size'];
    final size = parseBytes(valueAt(pending.current, path));
    if (size != null && size > to) pending.set(path, _sizeText(to));
  }

  pending
    ..set(['memory', 'instructions', 0, 'offset'], base)
    ..set(['memory', 'data', 0, 'offset'], _sizeText(half));
  limit('instructions', half - start);
  limit('data', half);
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
