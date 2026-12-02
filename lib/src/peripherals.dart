/// Os periféricos do SoC como instâncias nomeadas: cada uma tem um `kind`
/// (timer, gpio, seg_display…), um endereço livre alinhado à janela e,
/// para os que usam pinos da placa, o papel e o agrupamento dos pinos. Pode
/// haver quantas instâncias se queira de cada tipo (`TIMER0`, `TIMER1`…).
library;



import 'memory_model.dart';
import 'tools.dart';
import 'yaml_text.dart';

/// Os sinais que uma expressão do `board.yaml` nomeia, na ordem em que o
/// Tools os expande: `LEDR[9:0]` dá `LEDR[9]` a `LEDR[0]`, e `HEX[5:0][6:0]`
/// dá `HEX5[6]` a `HEX0[0]` (o primeiro intervalo é o índice no nome).
List<String> expandSignals(String expr) {
  final ranges = RegExp(r'\[(\d+):(\d+)\]').allMatches(expr).toList();
  if (ranges.isEmpty) return [expr];
  final name = expr.substring(0, ranges.first.start);
  List<int> span(RegExpMatch m) {
    final hi = int.parse(m.group(1)!), lo = int.parse(m.group(2)!);
    return hi >= lo ? [for (var i = hi; i >= lo; i--) i] : [for (var i = hi; i <= lo; i++) i];
  }

  if (ranges.length == 1) return [for (final i in span(ranges[0])) '$name[$i]'];
  return [
    for (final i in span(ranges[0]))
      for (final j in span(ranges[1])) '$name$i[$j]',
  ];
}

/// Um tipo de periférico que o app sabe descrever.
class PeripheralKind {
  const PeripheralKind(this.kind, this.title, this.description,
      {this.roles = const [], this.defaultSize = '16', this.single = false});

  /// O `kind` no `platform.yaml`.
  final String kind;
  final String title;
  final String description;

  /// Papéis de E/S da placa que o tipo usa (`gpio`: `leds`, `switches`,
  /// `keys`; `seg_display`: `display`). Vazio se o papel não se escolhe.
  final List<String> roles;

  /// Tamanho do bloco de registradores, quando não depende do agrupamento.
  final String defaultSize;

  /// Só pode haver uma instância no projeto (o CLINT e o PLIC são únicos no SoC).
  final bool single;
}

final peripheralKinds = <PeripheralKind>[
  PeripheralKind('timer', 'Temporizador', 'Contador de uso geral.', defaultSize: '64'),
  PeripheralKind('gpio', 'GPIO', 'Pinos de E/S da placa: LEDs, chaves, botões ou segmentos dos displays.', roles: ['leds', 'switches', 'keys', 'display']),
  PeripheralKind('seg_display', '7-Seg · Hexadecimal', 'Escreve um dígito hexadecimal por display; o periférico converte para segmentos.', roles: ['display']),
  PeripheralKind('uart', 'UART · Serial', 'Porta serial do console, por linha serial (TX e RX).'),
  PeripheralKind('uart_pins', 'UART · Pinos da placa', 'Porta serial ligada aos pinos TX e RX da placa.'),
  PeripheralKind('uart_jtag', 'UART · JTAG', 'Porta serial pelo cabo de programação (JTAG), sem pino.', single: true),
  PeripheralKind('clint', 'CLINT', 'Temporizador e interrupção de software do núcleo.', defaultSize: '64K', single: true),
  PeripheralKind('plic', 'PLIC', 'Controlador das interrupções externas.', defaultSize: '4M', single: true),
  PeripheralKind('flash_ctrl', 'Controlador da FLASH', 'Comandos do chip de FLASH, para atualizar o programa.', defaultSize: '64'),
  for (final s in externalSpecs) PeripheralKind(s.kind, s.title, s.description, defaultSize: '${s.bytesOf(null)}'),
];

/// Os tipos que o Tools reconhece pelo `kind` (`memory_map/kinds.py`): os
/// demais periféricos são janelas (`base` e `size`) que o Tools identifica
/// pelo nome.
const toolsKinds = {'timer', 'gpio', 'seg_display', ...externalKinds};

/// Os `kind` dos periféricos externos (`EXTERNAL` do Tools).
const externalKinds = {'ps2', 'video', 'hdmi', 'hdmi_audio', 'hdmi_tmds', 'wifi', 'mipi', 'uart_serial', 'audio', 'sd_spi', 'sd_native', 'eth', 'adc', 'spi', 'adxl345', 'i2c', 'lcd', 'ir', 'usb', 'tv'};

/// O nome fixo da janela de um tipo que o Tools identifica pelo nome
/// (`UART`, `CLINT`…), ou null para os tipos de nome livre. As três UARTs do
/// app são a mesma janela `UART`; o meio (JTAG ou pinos) vai em `console`.
String? fixedName(String kind) => switch (kind) {
      'uart' || 'uart_pins' || 'uart_jtag' => 'UART',
      'clint' => 'CLINT',
      'plic' => 'PLIC',
      'flash_ctrl' => 'FLASH_CTRL',
      _ => null,
    };

PeripheralKind? kindOf(String kind) {
  for (final k in peripheralKinds) {
    if (k.kind == kind) return k;
  }
  return null;
}

/// O agrupamento dos pinos de um papel é explícito: uma lista de grupos, e
/// cada grupo é uma lista de índices de pinos (`[[0,1,2,3],[4,5]]`), cada
/// grupo com o seu registrador. O pino que não está em nenhum grupo fica
/// desligado. `all` e `solo` são atalhos para um grupo com todos os pinos e
/// para um grupo por pino; `pairs` e `trios` formam grupos de 2 e de 3.
Object? normalizeGroups(Object? groups) {
  if (groups is String) return groups;
  if (groups is List) {
    return [
      for (final g in groups)
        if (g is List) [for (final i in g) if (i is int) i],
    ];
  }
  return 'all';
}

/// Os grupos como listas de índices, para [n] pinos. Um atalho se expande;
/// uma lista explícita fica como está.
List<List<int>> expandGroups(Object? groups, int n) {
  if (groups is List) {
    return [
      for (final g in groups)
        if (g is List) [for (final i in g) if (i is int) i],
    ];
  }
  final all = [for (var i = 0; i < n; i++) i];
  return switch (groups) {
    'solo' => [for (final i in all) [i]],
    'pairs' => [for (var i = 0; i < n; i += 2) all.sublist(i, i + 2 > n ? n : i + 2)],
    'trios' => [for (var i = 0; i < n; i += 3) all.sublist(i, i + 3 > n ? n : i + 3)],
    _ => n == 0 ? [] : [all],
  };
}

/// O agrupamento é um atalho (`all`, `solo`) e não uma lista explícita.
bool isGroupShortcut(Object? groups) => groups is String;

/// O texto de um agrupamento para uma tabela: o atalho ou `[[0,1],[2,3]]`.
String groupsText(Object? groups) {
  if (groups is String) return groups;
  if (groups is List) return '[${groups.map((g) => '[${(g as List).join(',')}]').join(',')}]';
  return '';
}

/// Lê o texto de um agrupamento (`solo`, `all`, `pairs`, `trios` ou
/// `[[0,1],[2,3]]`). Null se não entende.
Object? parseGroupsText(String text) {
  final t = text.replaceAll(' ', '');
  if (const {'all', 'solo', 'pairs', 'trios'}.contains(t)) return t;
  final m = RegExp(r'^\[(\[\d+(,\d+)*\](,\[\d+(,\d+)*\])*)?\]$').firstMatch(t);
  if (m == null) return null;
  return [
    for (final g in RegExp(r'\[(\d+(?:,\d+)*)\]').allMatches(t.substring(1)))
      [for (final i in g.group(1)!.split(',')) int.parse(i)],
  ];
}

/// O problema de um agrupamento para [n] pinos, ou null se está certo:
/// índice que a placa não tem, pino repetido, grupo vazio ou com mais de
/// 32 pinos, ou nenhum pino ligado. Pino fora de todos os grupos é válido
/// (fica desligado).
String? groupsProblem(Object? groups, int n) {
  final lists = expandGroups(groups, n);
  if (lists.isEmpty || lists.every((g) => g.isEmpty)) return 'Nenhum pino ligado: escolha ao menos um.';
  final seen = <int>{};
  for (final g in lists) {
    if (g.isEmpty) return 'Há um grupo vazio.';
    if (g.length > 32) return 'Um grupo tem no máximo 32 pinos.';
    for (final i in g) {
      if (i < 0 || i >= n) return 'A placa não tem o pino $i (tem $n).';
      if (!seen.add(i)) return 'O pino $i está em dois grupos.';
    }
  }
  return null;
}

/// Uma instância de periférico no `platform.yaml`.
class PeripheralInstance {
  PeripheralInstance({
    required this.name,
    required this.kind,
    required this.address,
    required this.size,
    this.role,
    this.groups,
    this.tx,
    this.rx,
    Map<String, Object?>? extra,
  }) : extra = extra ?? {};

  /// Variante e campos extras de um periférico externo (`device`, `chip`,
  /// `cs_count`…), como o `platform.yaml` os escreve.
  Map<String, Object?> extra;

  /// Nome da instância (`TIMER0`): a chave em `peripherals`.
  String name;

  /// O `kind` do periférico.
  String kind;

  /// Endereço absoluto da janela; null se o texto digitado não é válido.
  int? address;

  /// Bytes de registradores, como o arquivo os escreve (`64`, `64K`).
  String size;

  /// Papel de E/S da placa que o `gpio` ou o `seg_display` usa.
  String? role;

  /// Agrupamento dos pinos: um atalho (`all`, `solo`) ou a lista explícita de
  /// grupos, cada um uma lista de índices de pinos.
  Object? groups;

  /// Pinos TX e RX da UART serial, quando a placa não tem UART própria e o
  /// usuário a liga a pinos do header GPIO (por exemplo `GPIO_0[0]`).
  String? tx;
  String? rx;

  PeripheralInstance copy() => PeripheralInstance(
      name: name, kind: kind, address: address, size: size, role: role, groups: groups, tx: tx, rx: rx, extra: {...extra});
}

/// O tipo e o papel de um nome do formato antigo (`SWITCHES`, `DISPLAY`…),
/// para ler os moldes que ainda não trazem `kind`.
({String kind, String? role})? kindFromName(String name) {
  final base = name.toUpperCase().replaceAll(RegExp(r'\d+$'), '');
  return switch (base) {
    'SWITCHES' => (kind: 'gpio', role: 'switches'),
    'KEYS' => (kind: 'gpio', role: 'keys'),
    'LEDS' || 'LEDR' => (kind: 'gpio', role: 'leds'),
    'DISPLAY' => (kind: 'seg_display', role: 'display'),
    'TIMER' => (kind: 'timer', role: null),
    'UART' => (kind: 'uart', role: null),
    'UART_PINS' => (kind: 'uart_pins', role: null),
    'UART_JTAG' => (kind: 'uart_jtag', role: null),
    'CLINT' => (kind: 'clint', role: null),
    'PLIC' => (kind: 'plic', role: null),
    'FLASH_CTRL' => (kind: 'flash_ctrl', role: null),
    'PS2_KEYBOARD' => (kind: 'ps2_keyboard', role: null),
    'PS2_MOUSE' => (kind: 'ps2_mouse', role: null),
    'VIDEO' => (kind: 'video', role: null),
    _ => null,
  };
}

/// As instâncias de um `platform.yaml`, na ordem do arquivo (a ordem dos
/// índices). Sem `kind`, ele vem do nome.
List<PeripheralInstance> instancesOf(Map<String, dynamic> doc) {
  final out = <PeripheralInstance>[];
  for (final e in peripheralsOf(doc).entries) {
    final inferred = kindFromName(e.key);
    var kind = '${e.value['kind'] ?? inferred?.kind ?? ''}';
    if (kind.isEmpty) continue;
    // A janela `UART` é a mesma nos dois meios; o `console` diz qual.
    if (kind == 'uart') {
      kind = e.value['kind'] == 'uart' ? 'uart_serial' : '${doc['console']}' == 'pinos' ? 'uart_pins' : 'uart_jtag';
    }
    final role = e.value['role'] ?? inferred?.role;
    final def = kindOf(kind);
    final groups = e.value['groups'];
    out.add(PeripheralInstance(
      name: e.key,
      kind: kind,
      address: evalBytes(e.value['base']),
      size: '${e.value['size'] ?? (externalOf(kind) != null ? externalOf(kind)!.bytesOf('${externalExtra(kind, e.value)[externalOf(kind)!.variantField]}') : def?.defaultSize) ?? '16'}',
      role: role == null ? null : '$role',
      groups: groups != null
          ? normalizeGroups(groups)
          : (def != null && def.roles.isNotEmpty ? 'all' : null),
      tx: e.value['tx'] == null ? null : '${e.value['tx']}',
      rx: e.value['rx'] == null ? null : '${e.value['rx']}',
      extra: externalExtra(kind, e.value),
    ));
  }
  return out;
}

/// Um nome livre para uma nova instância de [kind] (`TIMER0`, `TIMER1`…);
/// o `gpio` leva o papel (`LEDS0`).
String nextName(String kind, String? role, Iterable<String> taken) {
  final fixed = fixedName(kind);
  if (fixed != null) return fixed;
  final base = (kind == 'gpio' && role != null ? role : kind).toUpperCase();
  final used = taken.toSet();
  var i = 0;
  while (used.contains('$base$i')) {
    i++;
  }
  return '$base$i';
}

/// Um nome de instância válido: letras, dígitos e sublinhado, começando por letra.
bool validInstanceName(String name) => RegExp(r'^[A-Za-z][A-Za-z0-9_]*$').hasMatch(name);

// ---- a placa ------------------------------------------------------------

/// Quantos pinos (ou dígitos) o papel tem na placa; 0 se não tem.
int roleCount(String role, BoardInfo board) {
  final expr = board.io[role];
  return expr == null ? 0 : signalCount(expr);
}

/// A placa tem o recurso de que o tipo (e o papel) precisam?
bool boardHas(String kind, String? role, BoardInfo board) => switch (kind) {
      'gpio' => role != null && board.io.containsKey(role),
      'seg_display' => board.io.containsKey('display'),
      'uart_pins' => board.uart.isNotEmpty,
      'ps2_keyboard' => ps2Pins(board, mouse: false).isNotEmpty,
      'ps2_mouse' => ps2Pins(board, mouse: true).isNotEmpty,
      _ => externalOf(kind) == null || busCount(externalOf(kind)!.role, board) > 0,
    };

/// Os sinais da placa que a instância usa, com o pino real de cada um
/// (`pins.yaml`). Vazio se não usa pino ou a placa não o tem.
List<({String signal, String pin})> pinsOf(PeripheralInstance inst, BoardInfo board) {
  switch (inst.kind) {
    case 'gpio':
      return inst.role == null ? const [] : pinsOfRole(inst.role!, board);
    case 'seg_display':
      return pinsOfRole('display', board);
    case 'uart_pins':
      final byName = {for (final s in board.pins) s.name: s.pin};
      if (board.uart.isEmpty) {
        return [
          if (inst.tx != null) (signal: 'TX · ${inst.tx}', pin: byName[inst.tx] ?? '?'),
          if (inst.rx != null) (signal: 'RX · ${inst.rx}', pin: byName[inst.rx] ?? '?'),
        ];
      }
      return [
        for (final e in board.uart.values)
          for (final s in expandSignals(e)) (signal: s, pin: byName[s] ?? '?'),
      ];
    case 'video':
      final vp = videoPins(board);
      if (vp.isNotEmpty) return vp;
      return busPins(inst, board);
    case 'ps2_keyboard':
      return ps2Pins(board, mouse: false);
    case 'ps2_mouse':
      return ps2Pins(board, mouse: true);
    default:
      return busPins(inst, board);
  }
}

/// Os pinos de um periférico externo: os sinais do papel em `buses` (a cópia
/// que cabe à instância, na ordem de `peripherals`), com o pino real de cada um.
List<({String signal, String pin})> busPins(PeripheralInstance inst, BoardInfo board) {
  final ext = externalOf(inst.kind);
  final copies = ext == null ? null : board.buses[ext.role];
  if (copies == null || copies.isEmpty) return const [];
  final byName = {for (final s in board.pins) s.name: s.pin};
  final pins = inst.kind == 'ps2' && inst.extra['device'] == 'mouse' && copies.length > 1 ? copies[1] : copies.first;
  return [
    for (final e in pins.entries)
      if (e.key != 'chip')
        for (final s in expandSignals(e.value)) (signal: '${e.key} · ', pin: byName[s] ?? '?'),
  ];
}

/// Os pinos do vídeo: todo sinal do `pins.yaml` que começa pelo prefixo de
/// `io.video.signals` (por exemplo `VGA_`).
List<({String signal, String pin})> videoPins(BoardInfo board) {
  final prefix = board.video['signals'];
  if (prefix == null || prefix.isEmpty) return const [];
  return [
    for (final s in board.pins)
      if (s.name.startsWith('${prefix}_')) (signal: s.name, pin: s.pin),
  ];
}

/// Os pinos PS/2 de teclado ou de mouse. As placas nomeiam diferente: a
/// DE0-CV tem `PS2_KBCLK`/`PS2_KBDAT` (teclado) e `PS2_MSCLK`/`PS2_MSDAT`
/// (mouse); a DE2-115 tem a porta 1 (`PS2_CLK`, `PS2_DAT`) e a 2
/// (`PS2_CLK2`, `PS2_DAT2`). O `board.yaml` não tem papel PS/2, então os
/// pinos saem do nome no `pins.yaml`.
List<({String signal, String pin})> ps2Pins(BoardInfo board, {required bool mouse}) {
  final keyboard = RegExp(r'^PS2_(KB)?(CLK|DAT)$');
  final second = RegExp(r'^PS2_(MS(CLK|DAT)|(CLK|DAT)2)$');
  return [
    for (final s in board.pins)
      if (mouse ? second.hasMatch(s.name) : keyboard.hasMatch(s.name)) (signal: s.name, pin: s.pin),
  ];
}

/// Os sinais de um papel de E/S da placa (`leds`, `switches`…) com o pino
/// real de cada um. Vazio se a placa não tem o papel.
List<({String signal, String pin})> pinsOfRole(String role, BoardInfo board) {
  final expr = board.io[role];
  if (expr == null) return const [];
  final byName = {for (final s in board.pins) s.name: s.pin};
  return [for (final s in expandSignals(expr)) (signal: s, pin: byName[s] ?? '?')];
}

/// Agrupa os pinos de um periférico em unidades: para o display, um grupo
/// por dígito (`HEX5` com seus 7 segmentos); para os demais, um grupo por
/// sinal. Mantém a ordem dos [pins].
List<({String name, List<({String signal, String pin})> pins})> groupPins(
    String? role, List<({String signal, String pin})> pins) {
  if (role != 'display') {
    return [for (final p in pins) (name: p.signal, pins: [p])];
  }
  final groups = <String, List<({String signal, String pin})>>{};
  for (final p in pins) {
    final m = RegExp(r'^(.*?)\[\d+\]$').firstMatch(p.signal);
    groups.putIfAbsent(m?.group(1) ?? p.signal, () => []).add(p);
  }
  return [for (final e in groups.entries) (name: e.key, pins: e.value)];
}

// ---- tamanho e endereço -------------------------------------------------

/// O tamanho do bloco de uma instância, em bytes de registradores. O `gpio`
/// leva 64 bytes por grupo; o `seg_display`, uma palavra por grupo; os
/// demais, o tamanho do tipo. O usuário não o vê: o app o mantém coerente.
String sizeFor(PeripheralInstance inst, BoardInfo board) {
  final def = kindOf(inst.kind);
  final mode = inst.groups ?? 'all';
  final ext = externalOf(inst.kind);
  if (ext != null) {
    final v = ext.variantField.isEmpty ? null : '${inst.extra[ext.variantField] ?? ext.defaultVariant}';
    return '${ext.bytesOf(v)}';
  }
  if (inst.kind == 'gpio' && inst.role != null) {
    final bytes = expandGroups(mode, roleCount(inst.role!, board)).length * 64;
    return '${bytes < 64 ? 64 : bytes}';
  }
  if (inst.kind == 'seg_display') {
    final bytes = expandGroups(mode, roleCount('display', board)).length * 4;
    return '${bytes < 16 ? 16 : bytes}';
  }
  return def?.defaultSize ?? inst.size;
}

/// Lê um endereço digitado em hexadecimal (`0x80001000`) ou decimal.
int? parseAddress(String text) {
  final t = text.trim().replaceAll('_', '');
  if (t.isEmpty) return null;
  return t.toLowerCase().startsWith('0x') ? int.tryParse(t.substring(2), radix: 16) : int.tryParse(t);
}

/// Um endereço em hexadecimal com 8 dígitos, como o `platform.yaml` o escreve.
String hex(int v) => '0x${v.toRadixString(16).toUpperCase().padLeft(8, '0')}';

/// Confere as instâncias e devolve o problema de cada uma (nome → mensagem):
/// nome inválido ou repetido, endereço inválido, desalinhado, fora do espaço,
/// ou sobreposto a outra janela ou às memórias ([segments]). O tamanho da
/// janela vem do tamanho da instância e o usuário não o vê.
Map<String, String> checkPeripherals(
  List<PeripheralInstance> instances,
  int bits,
  List<({String name, int base, int bytes})> segments,
) {
  final problems = <String, String>{};
  final windows = <String, ({int base, int end})>{};
  final seen = <String>{};
  final singles = <String>{};
  for (final inst in instances) {
    final name = inst.name;
    if (!validInstanceName(name)) {
      problems[name] = 'Nome inválido: use letras, números e _, começando por letra.';
      continue;
    }
    if (!seen.add(name)) {
      problems[name] = 'Já existe um periférico com este nome.';
      continue;
    }
    final slot = fixedName(inst.kind);
    if (slot != null && !singles.add(slot)) {
      problems[name] = 'Só pode haver um ${kindOf(inst.kind)!.title} no projeto.';
      continue;
    }
    final addr = inst.address;
    if (addr == null) {
      problems[name] = 'Endereço inválido: use hexadecimal, por exemplo 0x80001000.';
      continue;
    }
    final window = windowBytes(evalBytes(inst.size) ?? 16);
    if (addr % window != 0) {
      problems[name] = 'O endereço precisa ser múltiplo de ${hex(window)}.';
      continue;
    }
    if (addr + window > (1 << bits)) {
      problems[name] = 'O endereço passa do espaço de $bits bits.';
      continue;
    }
    for (final s in segments) {
      if (addr < s.base + s.bytes && s.base < addr + window) {
        problems[name] = 'Sobrepõe a ${s.name} (${hex(s.base)}).';
        break;
      }
    }
    if (problems.containsKey(name)) continue;
    for (final o in windows.entries) {
      if (addr < o.value.end && o.value.base < addr + window) {
        problems[name] = 'Sobrepõe ${o.key} (${hex(o.value.base)}).';
        break;
      }
    }
    windows[name] = (base: addr, end: addr + window);
  }
  return problems;
}

/// Um endereço livre para uma janela de [window] bytes: o primeiro alinhado
/// a partir da metade de cima do espaço de [bits] bits que não se sobrepõe a
/// [taken] nem aos [segments].
int suggestAddress(
  int window,
  int bits,
  Iterable<({int base, int end})> taken,
  List<({String name, int base, int bytes})> segments,
) {
  var addr = (1 << (bits - 1));
  addr = (addr + window - 1) ~/ window * window;
  bool free(int a) =>
      !taken.any((t) => a < t.end && t.base < a + window) &&
      !segments.any((s) => a < s.base + s.bytes && s.base < a + window);
  while (!free(addr) && addr + window <= (1 << bits)) {
    addr += window;
  }
  return addr;
}

// ---- gravação -----------------------------------------------------------

/// O mapa `peripherals` das instâncias, na ordem dada (a ordem do arquivo é
/// a ordem dos índices): `kind`, `base`, `size` e, para os que usam pinos,
/// `role` e `groups`.
Map<String, dynamic> peripheralMap(List<PeripheralInstance> instances) => {
      for (final i in instances)
        if (i.address != null)
          fixedName(i.kind) ?? i.name: {
            // O Tools só aceita `kind` em timer, gpio e seg_display; os
            // demais são janelas que ele reconhece pelo nome.
            if (toolsKinds.contains(i.kind)) 'kind': externalOf(i.kind)?.yamlKind ?? i.kind,
            if (i.role != null && (kindOf(i.kind)?.roles.isNotEmpty ?? false)) 'role': i.role,
            'base': i.address,
            // A janela do gpio e do seg_display vem dos grupos: não se escreve.
            if (!const {'gpio', 'seg_display'}.contains(i.kind) && externalOf(i.kind) == null) 'size': i.size,
            if (i.tx != null) 'tx': i.tx,
            if (i.rx != null) 'rx': i.rx,
            ...i.extra,
            if (i.groups != null && (kindOf(i.kind)?.roles.isNotEmpty ?? false)) 'groups': i.groups,
          },
    };

/// O mapa `peripherals` a gravar sobre o do arquivo ([doc]): a entrada que o
/// usuário não mudou fica como está, a que mudou mantém as chaves que o app
/// não conhece (`instance`, `need`, genéricos) e a que o app não reconhece
/// fica no mesmo lugar, porque a ordem do arquivo é a ordem dos índices.
Map<String, dynamic> mergedPeripheralMap(Map<String, dynamic> doc, List<PeripheralInstance> instances) {
  final original = peripheralsOf(doc);
  final read = {for (final i in instancesOf(doc)) i.name: i};
  final out = <MapEntry<String, dynamic>>[];
  for (final inst in instances) {
    final before = read[inst.name];
    final kept = before == null ? null : original[inst.name];
    final generated = peripheralMap([inst]);
    if (generated.isEmpty) {
      // Endereço que o app não sabe ler: fica o que o arquivo diz.
      if (kept != null && before!.address == null) out.add(MapEntry(inst.name, kept));
      continue;
    }
    final key = generated.keys.single;
    final entry = generated.values.single as Map;
    if (kept == null) {
      out.add(MapEntry(key, entry));
      continue;
    }
    final unchanged = peripheralMap([before!]);
    if (unchanged.isNotEmpty && _sameYaml(unchanged.values.single, entry)) {
      out.add(MapEntry(key, kept));
      continue;
    }
    // Chaves que o app escreve: saem do original para valer só o que ele gerou.
    final managed = {
      'kind', 'role', 'roles', 'base', 'groups', 'tx', 'rx',
      ...before.extra.keys,
      ...inst.extra.keys,
      if (const {'gpio', 'seg_display'}.contains(inst.kind)) 'size',
    };
    out.add(MapEntry(key, {
      for (final e in kept.entries)
        if (!managed.contains(e.key)) e.key: e.value,
      ...entry,
    }));
  }
  var index = 0;
  for (final e in original.entries) {
    if (!read.containsKey(e.key) && !out.any((o) => o.key == e.key)) {
      out.insert(index < out.length ? index : out.length, MapEntry(e.key, e.value));
    }
    index++;
  }
  return Map.fromEntries(out);
}

bool _sameYaml(Object? a, Object? b) => emitLines(a, 0).join('\n') == emitLines(b, 0).join('\n');

/// Grava as instâncias no [yaml]: o bloco `peripherals:` e, para cada papel de
/// E/S da placa que uma instância usa e o bloco `io:` ainda não cita, o
/// papel (com a contagem da placa).
void applyPeripherals(
  YamlText yaml,
  Map<String, dynamic> doc,
  List<PeripheralInstance> instances,
  BoardInfo board,
) {
  yaml.replaceBlock('peripherals', emitLines(mergedPeripheralMap(doc, instances), 2));
  for (final inst in instances) {
    if (fixedName(inst.kind) == 'UART') yaml.setOrAppendTop('console', inst.kind == 'uart_pins' ? 'pinos' : 'jtag');
  }
  final io = doc['io'] is Map
      ? <String, dynamic>{for (final e in (doc['io'] as Map).entries) '${e.key}': e.value}
      : <String, dynamic>{};
  var added = false;
  for (final inst in instances) {
    final role = inst.kind == 'seg_display' ? 'display' : (inst.kind == 'gpio' ? inst.role : null);
    if (role == null) continue;
    if (!io.containsKey(role) && board.io.containsKey(role)) {
      io[role] = {'count': roleCount(role, board), 'need': 'optional'};
      added = true;
    }
  }
  if (!added) return;
  if (doc['io'] is! Map) yaml.setOrAppendTop('io', '');
  yaml.replaceBlock('io', emitLines(io, 2));
}

/// Os pinos da placa (índices dentro do papel) que a instância controla.
/// O `seg_display` conta dígitos; vira índices de segmento para comparar com
/// um `gpio` do papel `display`, que conta segmentos.
Set<int> pinIndexes(PeripheralInstance inst, BoardInfo board) {
  final role = inst.kind == 'seg_display' ? 'display' : inst.role;
  if (role == null || !boardHas(inst.kind, role, board)) return {};
  final n = roleCount(role, board);
  final used = {for (final g in expandGroups(inst.groups, inst.kind == 'seg_display' ? groupPins('display', pinsOfRole('display', board)).length : n)) ...g};
  if (inst.kind != 'seg_display') return used;
  final digits = groupPins('display', pinsOfRole('display', board)).length;
  final per = digits == 0 ? 0 : n ~/ digits;
  return {for (final d in used) for (var s = 0; s < per; s++) d * per + s};
}

/// Instâncias que ligam o mesmo pino da placa (nome → mensagem): um pino só
/// pode ter um periférico.
Map<String, String> pinConflicts(List<PeripheralInstance> instances, BoardInfo board) {
  final out = <String, String>{};
  for (var a = 0; a < instances.length; a++) {
    for (var b = a + 1; b < instances.length; b++) {
      final ra = instances[a].kind == 'seg_display' ? 'display' : instances[a].role;
      final rb = instances[b].kind == 'seg_display' ? 'display' : instances[b].role;
      if (ra == null || ra != rb) continue;
      final shared = pinIndexes(instances[a], board).intersection(pinIndexes(instances[b], board));
      if (shared.isEmpty) continue;
      out.putIfAbsent(instances[b].name, () => 'Os mesmos pinos já são de ${instances[a].name}: um pino só pode ter um periférico.');
    }
  }
  return out;
}

/// Os pinos de header da placa que a serial pode usar como TX (saída: só
/// `inout`) ou RX (entrada: `inout` ou `in`). Vem do `pins.yaml`: nomes de
/// header (`GPIO…`, `ARDUINO_IO…`, `EX_IO…`) com a direção que o arquivo diz;
/// o reset do Arduino e os pinos só de entrada ficam fora do TX.
List<({String name, String pin})> serialPins(BoardInfo board, {required bool tx}) {
  bool header(String n) => n.startsWith('GPIO') || n.startsWith('ARDUINO_IO') || n.startsWith('EX_IO');
  return [
    for (final s in board.pins)
      if (header(s.name) && !board.reserved.contains(s.name))
        if (tx ? (board.directions[s.name] ?? 'inout') == 'inout' : (board.directions[s.name] ?? 'inout') != 'out')
          (name: s.name, pin: s.pin),
  ];
}

/// O par RX e TX que a placa indica para um adaptador serial externo: os
/// manuais das placas com header Arduino rotulam `ARDUINO_IO[0]` como RXD e
/// `ARDUINO_IO[1]` como TXD. Null se a placa não tem esse header.
({String tx, String rx})? suggestedSerial(BoardInfo board) {
  final names = {for (final s in board.pins) s.name};
  return names.contains('ARDUINO_IO[0]') && names.contains('ARDUINO_IO[1]')
      ? (tx: 'ARDUINO_IO[1]', rx: 'ARDUINO_IO[0]')
      : null;
}

// ---- o que a placa tem ---------------------------------------------------

/// Um recurso da placa para a lista da primeira página. [supported] diz se o
/// app e o Tools sabem usá-lo como periférico; os demais só existem na placa.
class BoardFeature {
  const BoardFeature(this.label, this.detail, {this.supported = false});
  final String label;
  final String? detail;
  final bool supported;
}

/// Os recursos da placa: os papéis de E/S do `board.yaml` e, para o resto, os
/// sinais do `pins.yaml` agrupados pelo prefixo do nome (vídeo, áudio, SD,
/// ADC…). Cada linha traz a quantidade de pinos reais.
List<BoardFeature> boardFeatures(BoardInfo board) {
  final names = [for (final s in board.pins) s.name];
  int count(RegExp re) => names.where(re.hasMatch).length;
  final out = <BoardFeature>[];

  const roleLabels = {
    'leds': ('LEDs', true),
    'leds_green': ('LEDs verdes', true),
    'switches': ('Chaves', true),
    'keys': ('Botões', true),
    'display': ('Displays de 7 segmentos', true),
    'gpio': ('GPIO de uso geral', true),
    'ex_io': ('Pinos EX_IO', true),
    'hsmc': ('Conector HSMC', true),
  };
  for (final e in board.io.entries) {
    final l = roleLabels[e.key];
    if (l == null) continue;
    out.add(BoardFeature(l.$1, '${signalCount(e.value)}', supported: l.$2));
  }

  void add(String label, RegExp re, {bool supported = true, String? detail}) {
    if (count(re) > 0) out.add(BoardFeature(label, detail, supported: supported));
  }

  /// Quantos grupos de nomes distintos (`GPIO_0`, `GPIO_1`) o prefixo tem.
  int groups(RegExp re) => {for (final n in names) if (re.hasMatch(n)) re.firstMatch(n)!.group(1)}.length;

  if (board.video.isNotEmpty || count(RegExp(r'^VGA_')) > 0) out.add(const BoardFeature('Vídeo VGA', null, supported: true));
  if (count(RegExp(r'^[ob]?HDMI_(TX|CLK|S[CD][AL])')) > 0) out.add(const BoardFeature('Vídeo HDMI', null, supported: true));
  add('Áudio HDMI (I2S)', RegExp(r'^HDMI_(I2S|LRCLK|MCLK|SCLK)'));
  add('Áudio (codec)', RegExp(r'^AUD_'));
  add('Câmera MIPI', RegExp(r'^[iob]MIPI_'), supported: true);
  add('Wi-Fi (NINA)', RegExp(r'^[iob]WM_'), supported: true);
  if (board.uart.isNotEmpty) out.add(const BoardFeature('UART em pinos', null, supported: true));
  final ps2 = busCount('ps2', board);
  if (ps2 > 0) out.add(BoardFeature('PS/2', ps2 > 1 ? 'Teclado e Mouse (Cabo Y)' : 'Teclado ou Mouse', supported: true));
  add('Cartão SD', RegExp(r'^SD_'));
  add('Ethernet', RegExp(r'^ENET'));
  add('USB', RegExp(r'^(OTG|USB)_'));
  add('ADC', RegExp(r'^ADC_'));
  add('Acelerômetro (ADXL345)', RegExp(r'^G_?SENSOR'));
  add('I2C', RegExp(r'^(I2C_|EEP_I2C)'));
  add('Display LCD', RegExp(r'^LCD_'));
  add('Receptor IR', RegExp(r'^(IRDA|IR_)'));
  add('Entrada de vídeo (TV)', RegExp(r'^TD_'));
  final gpio = groups(RegExp(r'^(GPIO_?\d)'));
  if (count(RegExp(r'^GPIO')) > 0) out.add(BoardFeature('Header GPIO', gpio > 1 ? '$gpio conectores' : null));
  if (count(RegExp(r'^ARDUINO_')) > 0) out.add(const BoardFeature('Header Arduino', null));
  add('Pinos SMA', RegExp(r'^SMA_'), supported: false);
  for (final e in board.memoryInfo.entries) {
    final size = e.value.bytes ?? memoryChipBytes(e.value.chip, e.value.chips);
    out.add(BoardFeature(memoryLabel(e.key), size == null ? e.value.chip : formatBytes(size), supported: true));
  }
  for (final m in board.memories) {
    if (!board.memoryInfo.containsKey(m)) out.add(BoardFeature(memoryLabel(m), null, supported: true));
  }
  return out;
}

/// O tamanho de [chips] chips de SDRAM, lido do nome do chip: `IS42S16320D`
/// (largura 16, 32 Mi palavras), `AS4C4M16SA` (4 Mi palavras de 16 bits).
/// Null se o nome não segue um desses padrões.
int? memoryChipBytes(String chip, int chips) {
  final issi = RegExp(r'S(\d{2})(\d{3,4})').firstMatch(chip);
  if (issi != null) {
    final width = int.parse(issi.group(1)!);
    final words = int.parse(issi.group(2)!) * 1048576 ~/ 10;
    return words * width ~/ 8 * chips;
  }
  final sram = RegExp(r'IS61WV(\d{3,4})(\d{2})').firstMatch(chip);
  if (sram != null) return int.parse(sram.group(1)!) * 1024 * int.parse(sram.group(2)!) ~/ 8 * chips;
  final nor = RegExp(r'S29GL(\d{3})').firstMatch(chip);
  if (nor != null) return int.parse(nor.group(1)!) * 1048576 ~/ 8 * chips;
  final alliance = RegExp(r'(\d+)M(\d{2})').firstMatch(chip);
  if (alliance != null) {
    return int.parse(alliance.group(1)!) * 1048576 * int.parse(alliance.group(2)!) ~/ 8 * chips;
  }
  return null;
}

/// Um tamanho em bytes como `64 MiB`.
String formatBytes(int b) {
  if (b >= 1 << 30 && b % (1 << 30) == 0) return '${b >> 30} GiB';
  if (b >= 1 << 20) return '${b >> 20} MiB';
  if (b >= 1 << 10) return '${b >> 10} KiB';
  return '$b bytes';
}

// ---- periféricos externos (Tools 1.31) ------------------------------------

/// Um campo extra de um periférico externo, escrito como está no
/// `platform.yaml` (`cs_count`, `three_wire`…).
class ExtField {
  const ExtField(this.name, this.label, {this.isBool = false, this.initial});
  final String name;
  final String label;
  final bool isBool;
  final Object? initial;
}

/// Um periférico do repositório Peripherals que o topo da placa liga aos pinos
/// de um papel do `board.yaml` (`buses`). O espelho de `memory_map/kinds.py`
/// do Tools: o `kind`, o papel de pinos, a variante (`device`, `chip`) com a
/// janela de cada uma em bytes e os campos extras.
class ExternalSpec {
  const ExternalSpec(this.kind, this.role, this.title, this.description, this.variants,
      {this.variantField = '', this.fields = const [], String? yamlKind}) : yamlKind = yamlKind ?? kind;
  final String kind;
  final String role;
  final String title;
  final String description;

  /// Valor da variante → (rótulo, bytes de registradores). Chave vazia se há uma só.
  final Map<String, (String, int)> variants;
  final String variantField;
  final List<ExtField> fields;

  /// O `kind` que o Tools grava no `platform.yaml`; difere de [kind] só no UART
  /// externo, cujo nome no app (`uart_serial`) não colide com o do console.
  final String yamlKind;

  String get defaultVariant => variants.keys.first;
  int bytesOf(String? variant) => (variants[variant ?? defaultVariant] ?? variants.values.first).$2;
}

const externalSpecs = <ExternalSpec>[
  ExternalSpec('ps2', 'ps2', 'PS/2', 'Teclado ou mouse PS/2 da placa.',
      {'keyboard': ('Teclado', 16), 'mouse': ('Mouse', 32)}, variantField: 'device'),
  ExternalSpec('video', 'video', 'Saída de vídeo', 'VGA da placa, com framebuffer.', {'': ('', 256 * 1024)}),
  ExternalSpec('hdmi', 'hdmi', 'HDMI (transmissor)', 'Saída HDMI pelo ADV7513.', {'': ('', 256 * 1024)}),
  ExternalSpec('audio', 'audio', 'Áudio (codec)', 'Codec de áudio da placa.', {'': ('', 64)}),
  ExternalSpec('sd_spi', 'sd', 'Cartão SD · SPI', 'Cartão SD pelo modo SPI.', {'': ('', 32)}),
  ExternalSpec('sd_native', 'sd', 'Cartão SD · nativo', 'Cartão SD no modo nativo, blocos de 512 bytes.', {'': ('', 64)}),
  ExternalSpec('hdmi_audio', 'hdmi_audio', 'Áudio do HDMI', 'Áudio I2S enviado ao transmissor HDMI.', {'': ('', 64)}),
  ExternalSpec('hdmi_tmds', 'hdmi_tmds', 'HDMI direto (TMDS)', 'Saída HDMI com TMDS gerado pela FPGA, sem conversor de vídeo.', {'': ('', 256 * 1024)}),
  ExternalSpec('wifi', 'wifi', 'Wi-Fi (módulo NINA)', 'Ponte para o módulo Wi-Fi, por SPI ou UART.', {'': ('', 128)}),
  ExternalSpec('mipi', 'mipi', 'Câmera MIPI', 'Entrada da câmera MIPI CSI-2.', {'': ('', 64)}),
  ExternalSpec('eth', 'eth', 'Ethernet', 'MAC de 10, 100 e, no RGMII, 1000 Mbit/s.',
      {'mii': ('MII (10/100)', 256), 'rgmii': ('RGMII (1000)', 256)},
      variantField: 'mode', fields: [ExtField('phy_addr', 'Endereço do PHY', initial: 0)]),
  ExternalSpec('uart_serial', 'serial', 'UART serial externa', 'Porta serial além do console (rx, tx, e cts/rts opcionais).',
      {'': ('', 16)},
      yamlKind: 'uart', fields: [ExtField('has_flow_control', 'Controle de fluxo (RTS/CTS)', isBool: true, initial: false)]),
  ExternalSpec('adc', 'adc', 'ADC', 'Conversor analógico-digital.',
      {'adc128s022': ('ADC128S022', 64), 'ltc2308': ('LTC2308', 64), 'max10': ('ADC interno do MAX 10', 128)},
      variantField: 'chip'),
  ExternalSpec('spi', 'spi', 'SPI (mestre)', 'Mestre SPI genérico.', {'': ('', 32)},
      fields: [ExtField('cs_count', 'Linhas CS', initial: 1)]),
  ExternalSpec('adxl345', 'adxl345', 'Acelerômetro ADXL345', 'Acelerômetro, por SPI de 3 ou 4 fios.', {'': ('', 32)},
      fields: [ExtField('three_wire', 'SPI de 3 fios', isBool: true, initial: false)]),
  ExternalSpec('i2c', 'i2c', 'I2C (mestre)', 'Mestre I2C.', {'': ('', 32)}),
  ExternalSpec('lcd', 'lcd', 'Display LCD', 'LCD de caracteres (HD44780).', {'': ('', 32)}),
  ExternalSpec('ir', 'ir', 'Receptor IR', 'Receptor infravermelho.', {'': ('', 32)},
      fields: [ExtField('active_low', 'Ativo em nível baixo', isBool: true, initial: true)]),
  ExternalSpec('usb', 'usb', 'USB (CY7C67200)', 'Ponte USB e HPI.', {'': ('', 64)},
      fields: [ExtField('int_active_high', 'Interrupção ativa em nível alto', isBool: true, initial: false)]),
  ExternalSpec('tv', 'tv', 'Entrada de vídeo (TV)', 'Decodificador de TV da placa.', {'': ('', 64)}),
];

ExternalSpec? externalOf(String kind) {
  for (final s in externalSpecs) {
    if (s.kind == kind) return s;
  }
  return null;
}

/// Quantas cópias do papel [role] a placa tem: as de `buses` no
/// `board.yaml` e, se a placa ainda não traz `buses`, as que o `pins.yaml`
/// sugere pelo prefixo dos sinais.
int busCount(String role, BoardInfo board) {
  final declared = board.buses[role];
  if (declared != null) return declared.length;
  // Com `buses` na placa, só vale o que ela declara: o Tools recusa o papel que falta.
  if (board.buses.isNotEmpty && role != 'video') return 0;
  final names = [for (final s in board.pins) s.name];
  bool any(RegExp re) => names.any(re.hasMatch);
  return switch (role) {
    'ps2' => names.where(RegExp(r'^PS2_(KBCLK|CLK|MSCLK|CLK2)$').hasMatch).length,
    'video' => board.video.isNotEmpty || any(RegExp(r'^VGA_')) ? 1 : 0,
    'hdmi' => any(RegExp(r'^HDMI_TX_D')) ? 1 : 0,
    'hdmi_tmds' => any(RegExp(r'^oHDMI_TX')) ? 1 : 0,
    'wifi' => any(RegExp(r'^[iob]WM_')) ? 1 : 0,
    'mipi' => any(RegExp(r'^[iob]MIPI_')) ? 1 : 0,
    'audio' => any(RegExp(r'^AUD_')) ? 1 : 0,
    'sd' => any(RegExp(r'^SD_')) ? 1 : 0,
    'eth' => any(RegExp(r'^ENET')) ? 1 : 0,
    'adc' => any(RegExp(r'^ADC_')) ? 1 : 0,
    'adxl345' => any(RegExp(r'^G_?SENSOR')) ? 1 : 0,
    'i2c' => any(RegExp(r'^(I2C_|EEP_I2C)')) ? 1 : 0,
    'lcd' => any(RegExp(r'^LCD_')) ? 1 : 0,
    'ir' => any(RegExp(r'^(IRDA|IR_)')) ? 1 : 0,
    'usb' => any(RegExp(r'^(OTG|USB)_')) ? 1 : 0,
    'tv' => any(RegExp(r'^TD_')) ? 1 : 0,
    'hdmi_audio' => any(RegExp(r'^HDMI_(MCLK|SCLK|LRCLK|I2S)')) ? 1 : 0,
    _ => 0,
  };
}

/// A variante e os campos extras de uma entrada de periférico externo, lidos
/// do `platform.yaml` com o valor inicial para o que falta.
Map<String, Object?> externalExtra(String kind, Map entry) {
  final s = externalOf(kind);
  if (s == null) return {};
  return {
    if (s.variantField.isNotEmpty) s.variantField: entry[s.variantField] ?? s.defaultVariant,
    for (final f in s.fields) f.name: entry[f.name] ?? f.initial,
  };
}

/// Instâncias de periféricos externos além das cópias do papel que a placa
/// tem (nome → mensagem): cada instância usa uma cópia dos pinos do papel.
Map<String, String> busProblems(List<PeripheralInstance> instances, BoardInfo board) {
  final out = <String, String>{};
  final used = <String, int>{};
  for (final i in instances) {
    final ext = externalOf(i.kind);
    if (ext == null) continue;
    final have = busCount(ext.role, board);
    final n = used[ext.role] = (used[ext.role] ?? 0) + 1;
    if (have == 0) {
      out[i.name] = 'A placa não tem os pinos de ${ext.title}.';
    } else if (n > have) {
      out[i.name] = 'A placa só tem $have ${have == 1 ? 'cópia' : 'cópias'} dos pinos de ${ext.title}.';
    }
  }
  return out;
}

/// Os campos extras como texto de tabela (`device=mouse, cs_count=2`).
String extraText(Map<String, Object?> extra) => extra.entries.map((e) => '${e.key}=${e.value}').join(', ');

/// Lê o texto de [extraText]; números e `true`/`false` voltam com o tipo.
Map<String, Object?> parseExtraText(String text) {
  final out = <String, Object?>{};
  for (final part in text.split(',')) {
    final kv = part.split('=');
    if (kv.length != 2 || kv[0].trim().isEmpty) continue;
    final v = kv[1].trim();
    out[kv[0].trim()] = v == 'true' ? true : v == 'false' ? false : int.tryParse(v) ?? v;
  }
  return out;
}

/// O nome de uma memória do `board.yaml` para a lista da placa.
String memoryLabel(String key) => switch (key) {
      'serial_flash' => 'Memória FLASH serial',
      'onchip_flash' => 'Memória FLASH interna',
      _ => 'Memória ${key.toUpperCase()}',
    };
