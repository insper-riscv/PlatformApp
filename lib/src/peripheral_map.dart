/// A disposição dos periféricos a partir de um endereço base. Quem confere o
/// mapa é o Tools; aqui só se evita propor janelas que se sobrepõem.
library;

import 'memory_types.dart' show parseBytes;
import 'tools/models.dart';

/// O espaço de um periférico de tamanho desconhecido: a maior janela dos que
/// a base não dá o tamanho é a do vídeo.
const _unknownSlot = 256 * 1024;

/// O menor espaço: os padrões da base ficam separados por 4 KB.
const _minSlot = 4 * 1024;

String addressText(int value) =>
    '0x${value.toRadixString(16).toUpperCase().padLeft(8, '0')}';

/// A janela reservada para um periférico: a potência de dois que o cobre.
int slotOf(Map<dynamic, dynamic> block, Region? resolved) {
  final size =
      parseBytes(block['size']) ??
      (resolved != null && resolved.sizeBytes > 0
          ? resolved.sizeBytes
          : _unknownSlot);
  var slot = _minSlot;
  while (slot < size) {
    slot <<= 1;
  }
  return slot;
}

int _align(int value, int slot) => (value + slot - 1) ~/ slot * slot;

/// O menor endereço inicial entre os periféricos, ou null se nenhum o tem.
int? lowestBase(Map<dynamic, dynamic> peripherals) {
  final bases = [
    for (final block in peripherals.values)
      if (block is Map) ?parseBytes(block['base']),
  ]..sort();
  return bases.firstOrNull;
}

/// Os periféricos em sequência a partir de [base], na ordem do documento,
/// cada um alinhado à própria janela.
Map<String, int> packPeripherals(
  Map<dynamic, dynamic> peripherals,
  int base,
  Map<String, Region> resolved,
) {
  var next = base;
  final placed = <String, int>{};
  for (final entry in peripherals.entries) {
    if (entry.value case final Map<dynamic, dynamic> block) {
      final slot = slotOf(block, resolved['${entry.key}']);
      final at = _align(next, slot);
      placed['${entry.key}'] = at;
      next = at + slot;
    }
  }
  return placed;
}

/// O primeiro endereço livre depois de todos os periféricos, para um de
/// janela [slot].
int nextFree(
  Map<dynamic, dynamic> peripherals,
  int slot,
  Map<String, Region> resolved,
) {
  var end = 0;
  for (final entry in peripherals.entries) {
    if (entry.value case final Map<dynamic, dynamic> block) {
      final at = parseBytes(block['base']);
      if (at == null) continue;
      final top = at + slotOf(block, resolved['${entry.key}']);
      if (top > end) end = top;
    }
  }
  return _align(end, slot);
}
