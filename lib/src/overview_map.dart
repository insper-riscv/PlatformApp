/// O mapa de endereços da aba Visão geral, montado do que o `platform show`
/// resolveu e, num Tools que não informa `resolved.memories`, do que o
/// documento permite calcular. Aqui não há widget: só os blocos, os buracos e
/// os fatos de cada memória.
library;

import 'dart:math' as math;

import 'memory_types.dart';
import 'tools/models.dart';

/// O que um bloco do mapa é.
enum MapKind { boot, instructions, data }

/// Uma linha do mapa: um bloco de memória ou o vazio entre dois blocos.
sealed class MapRow {
  const MapRow();
}

/// Uma memória do mapa.
class MapBlock extends MapRow {
  const MapBlock({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.base,
    required this.sizeBytes,
    this.facts = const [],
  });

  final MapKind kind;

  /// "BOOT_MEMORY", "Instruções 1", "Dados 2".
  final String title;

  /// O tipo, em palavras: "RAM interna do Core", "Chip SDRAM da placa".
  final String subtitle;

  /// Null quando o endereço depende de uma expressão do documento.
  final int? base;
  final int? sizeBytes;

  /// O que mais vale saber da memória, uma frase curta cada.
  final List<MapFact> facts;

  int? get end => base == null || sizeBytes == null ? null : base! + sizeBytes!;

  /// O último endereço que a memória ocupa.
  int? get last => end == null ? null : end! - 1;

  /// A altura mínima do bloco: cresce com o logaritmo do tamanho, para um
  /// bloco de 2K e um de 64M caberem na mesma coluna.
  double get height {
    final bytes = sizeBytes;
    if (bytes == null || bytes <= 0) return 64;
    final steps = math.max(0, (math.log(bytes) / math.ln2) - 10);
    return (48 + 10 * steps).clamp(64, 150).toDouble();
  }
}

/// Uma frase curta sobre uma memória, com o que ela explica ao passar o
/// mouse.
class MapFact {
  const MapFact(this.label, [this.detail]);

  final String label;
  final String? detail;
}

/// O vazio entre dois blocos. [hole] é o buraco dentro de uma zona (lê zero e
/// descarta a escrita); o resto é só faixa sem nada ligado.
class MapGap extends MapRow {
  const MapGap({required this.base, required this.sizeBytes, this.hole = true});

  final int base;
  final int sizeBytes;
  final bool hole;

  int get last => base + sizeBytes - 1;
}

/// Os endereços de um bloco ou buraco, como o `platform.yaml` os escreve.
String rangeText(int base, int last) =>
    '${addressText(base)} a ${addressText(last)}';

/// `4 KB`, `64 MB`; o que não é redondo sai com uma casa, `1,5 MB`.
String humanBytes(int bytes) {
  String unit(int size, String name) => bytes % size == 0
      ? '${bytes ~/ size} $name'
      : '${(bytes / size).toStringAsFixed(1).replaceAll('.', ',')} $name';
  if (bytes >= 1 << 30) return unit(1 << 30, 'GB');
  if (bytes >= 1 << 20) return unit(1 << 20, 'MB');
  if (bytes >= 1 << 10) return unit(1 << 10, 'KB');
  return '$bytes B';
}

/// O tipo de uma memória pelo que o usuário escolhe nele: RAM interna do
/// Core, memória simulada na FPGA ou chip da placa.
String memoryKindText(String type) => switch (type) {
  'onchip' => 'RAM interna do Core',
  'emulated' => 'Memória simulada na FPGA',
  'flash' => 'Chip FLASH NOR da placa',
  'sdram' => 'Chip SDRAM da placa',
  'sram' => 'Chip SRAM da placa',
  _ => type,
};

String _cacheText(Object? cache) {
  final bits = cache is Map ? cache['size_bits'] : null;
  return bits is int ? 'Cache de ${humanBytes(bits ~/ 8)}' : 'Com cache';
}

bool _declared(Object? value) => value != null && value != false;

List<MapFact> _storageFacts(Map<dynamic, dynamic> memory, bool? onBus) {
  final type = '${memory['type']}';
  final internal = type == 'onchip' || type == 'emulated';
  return [
    MapFact(
      (onBus ?? type != 'onchip') ? 'No barramento' : 'Direto no Core',
      (onBus ?? type != 'onchip')
          ? 'Ligada ao barramento do SoC, fora do Core.'
          : 'Ligada direto ao Core, sem atraso de barramento.',
    ),
    if (internal)
      memory['storage'] == 'lut'
          ? const MapFact('LUTs', 'Feita com as LUTs da FPGA.')
          : const MapFact('Blocos de RAM', 'Feita com blocos de RAM da FPGA.'),
  ];
}

/// Os blocos e os buracos do mapa, em ordem crescente de endereço; o que não
/// tem endereço conhecido vem no fim.
List<MapRow> buildMemoryMap(PlatformView view) {
  final document = view.document;
  final resolved = view.memories;
  final boot = _bootBlock(view);
  final instructions = memorySlots(
    document,
    'instructions',
    resolved: resolved,
  );
  final data = memorySlots(
    document,
    'data',
    resolved: resolved,
    freeData: true,
  );
  final roles = view.dataRoles ?? computedDataRoles(document, data);
  final flash = document['instr_banks'];
  final banks = flash is Map && flash['banks'] is List
      ? (flash['banks'] as List)
            .whereType<Map<dynamic, dynamic>>()
            .map((b) => '${b['name']}')
            .toList()
      : const <String>[];

  ResolvedMemory? known(String side, int index) =>
      resolved.where((m) => m.side == side && m.index == index).firstOrNull;

  final blocks = <MapBlock>[?boot];
  final instructionList = memoriesOf(document, 'instructions');
  for (final slot in instructions) {
    final memory = slot.index < instructionList.length
        ? instructionList[slot.index]
        : const <dynamic, dynamic>{};
    blocks.add(
      MapBlock(
        kind: MapKind.instructions,
        title: instructions.length > 1
            ? 'Instruções ${slot.index + 1}'
            : 'Instruções',
        subtitle: memoryKindText(slot.type),
        base: slot.base,
        sizeBytes: slot.size,
        facts: [
          ..._storageFacts({
            ...memory,
            'type': slot.type,
          }, known('instructions', slot.index)?.onBus ?? _bus(memory)),
          const MapFact(
            'Só de leitura',
            'O programa não escreve na zona de instruções.',
          ),
          if (_declared(memory['cache']))
            MapFact(
              _cacheText(memory['cache']),
              'Cache de instruções desta memória.',
            ),
          if (slot.index == 0 && banks.length > 1)
            MapFact(
              'Bancos ${banks.join(' e ')}',
              'A FLASH guarda mais de uma cópia do programa.',
            ),
        ],
      ),
    );
  }
  final dataList = memoriesOf(document, 'data');
  for (final slot in data) {
    final memory = slot.index < dataList.length
        ? dataList[slot.index]
        : const <dynamic, dynamic>{};
    blocks.add(
      MapBlock(
        kind: MapKind.data,
        title: data.length > 1 ? 'Dados ${slot.index + 1}' : 'Dados',
        subtitle: memoryKindText(slot.type),
        base: slot.base,
        sizeBytes: slot.size,
        facts: [
          ..._storageFacts({
            ...memory,
            'type': slot.type,
          }, known('data', slot.index)?.onBus ?? _bus(memory)),
          if (roles.cache == slot.index)
            MapFact(_cacheText(memory['cache']), 'Cache de dados do Core.'),
          if (roles.fetch == slot.index)
            const MapFact('Fetch', 'A busca de instruções lê desta memória.'),
          if (roles.hostWordsAndStack == slot.index)
            const MapFact(
              'tohost, fromhost, stdout e pilha',
              'Guarda as palavras tohost e fromhost, o buffer de stdout e '
                  'a pilha do programa.',
            ),
        ],
      ),
    );
  }

  if (blocks.length == (boot == null ? 0 : 1)) {
    blocks.addAll(_fromRegions(view));
  }

  final placed = [
    for (final b in blocks)
      if (b.base != null && b.sizeBytes != null) b,
  ]..sort((a, b) => a.base!.compareTo(b.base!));
  final unknown = [
    for (final b in blocks)
      if (b.base == null || b.sizeBytes == null) b,
  ];

  final holes = _holeBases(view, boot, instructions, data);
  final rows = <MapRow>[];
  var end = placed.isEmpty ? 0 : placed.first.base!;
  for (final block in placed) {
    if (block.base! > end) {
      rows.add(
        MapGap(
          base: end,
          sizeBytes: block.base! - end,
          hole: holes.contains(end),
        ),
      );
    }
    rows.add(block);
    if (block.end! > end) end = block.end!;
  }
  return [...rows, ...unknown];
}

bool? _bus(Map<dynamic, dynamic> memory) => memory['on_bus'] as bool?;

MapBlock? _bootBlock(PlatformView view) {
  final region = view.regions.where((r) => r.name == 'BOOT_MEMORY').firstOrNull;
  final boot = view.document['memory'] is Map
      ? (view.document['memory'] as Map)['boot']
      : null;
  final base = region != null
      ? parseAddress(region.base)
      : boot is Map
      ? parseBytes(boot['base'])
      : null;
  final size = region != null
      ? region.sizeBytes
      : boot is Map
      ? parseBytes(boot['size'])
      : null;
  if (base == null && size == null) return null;
  return MapBlock(
    kind: MapKind.boot,
    title: 'BOOT_MEMORY',
    subtitle: 'Código de partida',
    base: base,
    sizeBytes: size,
    facts: [
      if (boot is Map && boot['storage'] == 'lut')
        const MapFact('LUTs', 'Feita com as LUTs da FPGA.'),
    ],
  );
}

/// Sem `memory.<lado>` no documento (um projeto antigo), o que o Tools
/// resolveu por faixa.
List<MapBlock> _fromRegions(PlatformView view) => [
  for (final r in view.regions)
    if (r.name != 'BOOT_MEMORY')
      MapBlock(
        kind: r.name == 'DATA' ? MapKind.data : MapKind.instructions,
        title: r.name == 'DATA' ? 'Dados' : 'Instruções',
        subtitle: r.kind == null ? '' : memoryKindText(r.kind!),
        base: parseAddress(r.base),
        sizeBytes: r.sizeBytes,
      ),
];

/// Onde começa cada buraco: o que o Tools informou ou, num Tools que não
/// informa `resolved.memories`, o que as memórias deixam entre si.
Set<int> _holeBases(
  PlatformView view,
  MapBlock? boot,
  List<MemorySlot> instructions,
  List<MemorySlot> data,
) {
  if (view.memories.isNotEmpty) {
    return {
      for (final side in memorySides)
        for (final h in view.holes(side)) h.base,
    };
  }
  return {
    for (final h in holesBetween([
      if (boot?.base != null && boot?.sizeBytes != null)
        MemorySlot(-1, 'boot', boot!.base, boot.sizeBytes),
      ...instructions,
    ]))
      h.base,
    for (final h in holesBetween(data)) h.base,
  };
}

/// As janelas de periféricos, por endereço.
List<Region> windowsByAddress(Iterable<Region> regions) => regions.toList()
  ..sort(
    (a, b) => (parseAddress(a.base) ?? 0).compareTo(parseAddress(b.base) ?? 0),
  );

/// CLINT e PLIC não são periféricos de usuário: formam um grupo à parte.
bool isSystemWindow(Region region) =>
    const {'CLINT', 'PLIC'}.contains(region.name.toUpperCase());
