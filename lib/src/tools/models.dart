/// Leitura tipada do que o `base`, o `describe` e o `platform show|apply`
/// respondem. O app não calcula nada daqui: só mostra e devolve ao Tools.
library;

import 'changes.dart';

Map<String, dynamic> _map(Object? value) =>
    value is Map<String, dynamic> ? value : const {};

List<Map<String, dynamic>> _maps(Object? value) => [
  if (value is List)
    for (final v in value)
      if (v is Map<String, dynamic>) v,
];

List<String> _strings(Object? value) => [
  if (value is List)
    for (final v in value) '$v',
];

String? _text(Object? value) => value == null ? null : '$value';

/// `base status|fetch|update`.
class BaseStatus {
  BaseStatus(this.json);

  final Map<String, dynamic> json;

  String get path => '${json['path'] ?? ''}';
  bool get present => json['present'] == true;
  String? get source => _text(json['source']);
  String? get platformCommit => _text(json['platform_commit']);
  String? get remoteCommit => _text(json['remote_commit']);

  /// Null quando o remoto não foi consultado.
  bool? get updateAvailable => json['update_available'] as bool?;
  Map<String, dynamic> get modules => _map(json['modules']);
}

/// Um periférico que uma placa ou um alvo oferece.
class Offer {
  Offer(this.json);

  final Map<String, dynamic> json;

  /// O nome que o `new-project` recebe.
  String get name => '${json['offer']}';

  /// A chave em `peripherals`.
  String get key => '${json['key']}';
  String? get kind => _text(json['kind']);

  /// O valor a gravar em `peripherals.<key>`.
  Map<String, dynamic> get block => _map(json['block']);
  List<String> get signals => _strings(json['signals']);
}

class TargetInfo {
  TargetInfo(this.json);

  final Map<String, dynamic> json;

  String get name => '${json['name']}';
  bool get available => json['available'] == true;
  bool get needsBoard => json['needs_board'] == true;

  /// Padrões e ofertas dos alvos sem placa.
  Map<String, dynamic> get defaults => _map(json['defaults']);
  List<Offer> get peripherals => [
    for (final o in _maps(json['peripherals'])) Offer(o),
  ];
}

class PinInfo {
  PinInfo(this.json);

  final Map<String, dynamic> json;

  String get name => '${json['name']}';
  String get pin => '${json['pin']}';
  String get direction => '${json['direction'] ?? ''}';
  String get confirmed => '${json['confirmed'] ?? ''}';
  bool get conflict => json['conflict'] == true;
  String get ioStandard => '${json['io_standard'] ?? ''}';

  /// Verdadeiro nos pinos dos conectores de expansão.
  bool get free => json['free'] == true;

  /// O conector (`gpio`, `hsmc`) e o número do pino nele.
  String? get header => _text(json['header']);
  int? get headerIndex => json['header_index'] as int?;
}

/// Como um tipo de memória pode ser usado num lado da placa.
class MemoryTypeSupport {
  MemoryTypeSupport(this.json);

  final Map<String, dynamic> json;

  String get type => '${json['type']}';

  /// Quantas memórias do tipo o lado aceita; null sem limite.
  int? get max => json['max'] as int?;

  /// Vale como a única memória do lado.
  bool get alone => json['alone'] == true;

  /// Vale entre várias memórias do lado.
  bool get combined => json['combined'] == true;

  /// Entre várias, só vale como a primeira.
  bool get firstOnly => json['position'] == 'first';

  /// O segmento aceita a cache do lado.
  bool get cache => json['cache'] == true;

  /// Nas instruções: `any`, ou `first` quando o programa só é gravado em
  /// execução na primeira memória.
  String? get loader => _text(json['loader']);

  String? get hostAccess => _text(json['host_access']);

  /// Onde a placa guarda o tipo: `block`, e também `lut`. Um Tools que não
  /// informa o campo só oferece blocos de RAM.
  List<String> get storage =>
      json['storage'] is List ? _strings(json['storage']) : const ['block'];

  /// Se o Tools diz que a placa aceita o tipo em LUTs; null quando o campo
  /// `storage` não vem, e então vale só o `limits` do `describe`.
  bool? get lutAllowed =>
      json['storage'] is List ? storage.contains('lut') : null;
}

/// O que a placa oferece para a memória em lógica (`memory_support.logic`).
class LogicSupport {
  LogicSupport(this.json);

  final Map<String, dynamic> json;

  /// A família tem MLAB: a memória com escrita usa esses blocos; sem ele, usa
  /// registradores.
  bool get mlab => json['mlab'] == true;

  /// `alm` ou `le`.
  String? get logicUnit => _text(json['logic_unit']);
  int? get logicTotal => json['logic_total'] as int?;

  /// Estimativa dos bytes de memória com escrita que cabem em MLAB.
  int? get writableBytesEstimate => json['writable_bytes_estimate'] as int?;

  /// Verdadeiro: a JTAG regrava a primeira memória de instruções em lógica.
  /// Falso: o programa só muda gerando o bitstream de novo.
  bool get firstInstructionsLoader => json['first_instructions_loader'] == true;

  /// As demais memórias de instruções e a BOOT em lógica só recebem o conteúdo
  /// do bitstream.
  bool get romFromBitstream => json['rom_from_bitstream'] != false;

  /// Falso: a JTAG não alcança a RAM de dados em lógica.
  bool get dataHostAccess => json['data_host_access'] == true;
}

class SideSupport {
  SideSupport(this.json);

  final Map<String, dynamic> json;

  int? get maxMemories => json['max_memories'] as int?;
  late final List<MemoryTypeSupport> types = [
    for (final t in _maps(json['types'])) MemoryTypeSupport(t),
  ];

  MemoryTypeSupport? type(Object? name) =>
      types.where((t) => t.type == name).firstOrNull;
}

/// O `memory_support` de uma placa: o que cada lado aceita.
class MemorySupport {
  MemorySupport(this.json);

  final Map<String, dynamic> json;

  late final SideSupport instructions = SideSupport(_map(json['instructions']));
  late final SideSupport data = SideSupport(_map(json['data']));

  /// Onde a BOOT_MEMORY pode ficar; só blocos num Tools que não informa.
  List<String> get bootStorage => _map(json['boot'])['storage'] is List
      ? _strings(_map(json['boot'])['storage'])
      : const ['block'];

  /// Se a placa aceita a BOOT em LUTs; null quando o Tools não o informa.
  bool? get bootLutAllowed => _map(json['boot'])['storage'] is List
      ? bootStorage.contains('lut')
      : null;

  /// Null sem memória em lógica na base.
  late final LogicSupport? logic = json['logic'] is Map
      ? LogicSupport(_map(json['logic']))
      : null;

  /// Os chips que os dois lados podem dividir, cada um com o seu `offset`.
  List<String> get sharedChips => _strings(json['shared_chips']);

  SideSupport side(String name) => name == 'data' ? data : instructions;
}

class BoardInfo {
  BoardInfo(this.json);

  final Map<String, dynamic> json;

  String get name => '${json['name']}';
  String get title => '${json['title'] ?? name}';
  String get family => '${json['family'] ?? ''}';
  String get device => '${json['device'] ?? ''}';
  Map<String, dynamic> get io => _map(json['io']);
  Map<String, dynamic> get memories => _map(json['memories']);

  /// Null num Tools que não diz que memórias a placa aceita.
  late final MemorySupport? memorySupport = json['memory_support'] is Map
      ? MemorySupport(_map(json['memory_support']))
      : null;

  /// Os sinais que a placa dá a cada papel de periférico, um por cópia.
  Map<String, dynamic> get buses => _map(json['buses']);

  /// Os grupos de sinais (`UART_TXD`, `SD_DATA[3:0]`) que as cópias do papel
  /// [role] ligam no pino [pin].
  List<String> busSignals(String role, String pin) => [
    for (final copy in _maps(buses[role]))
      if (_map(copy['pins'])[pin] case final String signal) signal,
  ];
  Map<String, dynamic>? get video => json['video'] as Map<String, dynamic>?;
  bool get uartPins => _map(json['console'])['uart_pins'] == true;

  /// Null se a base não tem os padrões da placa.
  Map<String, dynamic>? get defaults =>
      json['defaults'] as Map<String, dynamic>?;
  List<Offer> get peripherals => [
    for (final o in _maps(json['peripherals'])) Offer(o),
  ];

  /// Só vêm no `describe --board`.
  List<PinInfo> get pins => [for (final p in _maps(json['pins'])) PinInfo(p)];
  List<String> get notes => _strings(json['notes']);
}

class ExtensionInfo {
  ExtensionInfo(this.name, this.implies);

  final String name;
  final List<String> implies;
}

/// Um parâmetro de `core.parameters`, que escolhe como o núcleo é feito.
class CoreParameter {
  CoreParameter(this.json);

  final Map<String, dynamic> json;

  String get name => '${json['name']}';

  /// `boolean`, o tipo enumerado, ou vazio para um número.
  String get type => '${json['type'] ?? ''}';
  List<String> get values => _strings(json['values']);

  /// O valor que vale quando o `platform.yaml` não escreve o parâmetro.
  String get fallback => '${json['default']}';

  /// O que o Tools diz do parâmetro.
  String get comment => '${json['comment'] ?? ''}';

  /// Ainda sem hardware: o Tools recusa qualquer valor fora do padrão.
  bool get planned => json['planned'] == true;

  /// Valores que já têm nome e ainda não têm hardware.
  List<String> get plannedValues => _strings(json['planned_values']);
}

/// Um perfil de `core.riscv_profile` e o que ele obriga.
class RiscvProfile {
  RiscvProfile(this.json);

  final Map<String, dynamic> json;

  String get name => '${json['name']}';
  int get xlen => json['xlen'] as int? ?? 32;

  /// `I` ou `E`.
  String get base => '${json['base'] ?? 'I'}';

  /// As extensões que o perfil obriga.
  List<String> get requires => _strings(json['requires']);

  /// Os valores que cada parâmetro pode ter neste perfil.
  Map<String, List<String>> get parameters => {
    for (final e in _map(json['parameters']).entries) e.key: _strings(e.value),
  };
}

class ProfilesInfo {
  ProfilesInfo(this.json);

  final Map<String, dynamic> json;

  List<String> get bases => _strings(json['bases']);
  late final List<ExtensionInfo> extensions = [
    for (final e in _maps(json['extensions']))
      ExtensionInfo('${e['name']}', _strings(e['implies'])),
  ];
  List<String> get extras => _strings(json['extras']);
  late final List<List<String>> mutuallyExclusive = [
    for (final g in json['mutually_exclusive'] as List? ?? const [])
      _strings(g),
  ];
  late final List<String> valid = _strings(json['valid']);

  /// O que cada extensão liga junto, as da matriz e os extras.
  Map<String, List<String>> get implies => {
    for (final e in extensions) e.name: e.implies,
    for (final e in _map(json['extra_implies']).entries)
      e.key: _strings(e.value),
  };

  /// Vazias num Tools que não informa os parâmetros nem os perfis.
  late final List<CoreParameter> parameters = [
    for (final p in _maps(json['parameters'])) CoreParameter(p),
  ];
  late final List<RiscvProfile> riscvProfiles = [
    for (final p in _maps(json['riscv_profiles'])) RiscvProfile(p),
  ];
}

class KindField {
  KindField(this.json);

  final Map<String, dynamic> json;

  String get name => '${json['name']}';

  /// `int`, `bool`, `choice`, `hex` ou `addr7`.
  String get type => '${json['type']}';
  List<String> get choices => _strings(json['choices']);

  /// As variantes em que o campo vale; vazio vale em todas.
  List<String> get only => _strings(json['only']);

  /// O valor do campo que escolhe a entidade, quando não é escrito.
  String? get fallback => _text(json['default']);
}

/// Um sinal da entidade de um periférico, a ligar num pino da placa.
class KindPin {
  KindPin(this.json);

  final Map<String, dynamic> json;

  String get name => '${json['name']}';

  /// `in`, `out` ou `inout`.
  String get direction => '${json['direction']}';

  /// As direções de sinal da placa que o Tools aceita.
  List<String> get accepts => _strings(json['accepts']);
  bool get required => json['required'] == true;

  /// Bits do sinal; 0 quando varia com um campo.
  int get width => json['width'] as int? ?? 1;

  /// O campo que liga o sinal (`opt_flow_control`); null vale sempre.
  String? get when => _text(json['when']);
}

class PeripheralKindInfo {
  PeripheralKindInfo(this.json);

  final Map<String, dynamic> json;

  String get kind => '${json['kind']}';
  List<String> get roles => _strings(json['roles']);
  List<KindField> get fields => [
    for (final f in _maps(json['fields'])) KindField(f),
  ];

  /// Os sinais da entidade que o bloco [block] escolhe, só os que valem com
  /// os campos dele.
  List<KindPin> pinsOf(Map<dynamic, dynamic> block) {
    final variants = _map(json['pins']);
    var chosen = variants[''];
    for (final field in fields) {
      final value = block[field.name] ?? field.fallback;
      if (chosen == null && field.choices.contains('$value')) {
        chosen = variants['$value'];
      }
    }
    return [
      for (final p in _maps(chosen))
        if (KindPin(p) case final pin
            when pin.when == null || '${block[pin.when]}' == 'true')
          pin,
    ];
  }
}

/// `describe`: tudo o que o app sabe sobre a base.
class BaseDescription {
  BaseDescription(this.json);

  final Map<String, dynamic> json;

  String? get platformCommit => _text(_map(json['source'])['platform_commit']);
  late final List<TargetInfo> targets = [
    for (final t in _maps(json['targets'])) TargetInfo(t),
  ];
  late final List<BoardInfo> boards = [
    for (final b in _maps(json['boards'])) BoardInfo(b),
  ];
  late final ProfilesInfo profiles = ProfilesInfo(_map(json['profiles']));
  late final List<PeripheralKindInfo> kinds = [
    for (final k in _maps(json['peripheral_kinds'])) PeripheralKindInfo(k),
  ];

  /// Se o Tools monta a memória simulada em LUTs (`storage: lut`): o
  /// `describe` lista em `limits.emulated_storage` onde ela pode ficar.
  bool get lutStorage =>
      _strings(_map(json['limits'])['emulated_storage']).contains('lut');

  /// Se a memória `onchip`, dentro do Core, pode ser feita em LUTs
  /// (`limits.onchip_storage`).
  bool get onchipLutStorage =>
      _strings(_map(json['limits'])['onchip_storage']).contains('lut');

  /// Se a BOOT_MEMORY pode ser feita em LUTs (`limits.boot_storage`).
  bool get bootLutStorage =>
      _strings(_map(json['limits'])['boot_storage']).contains('lut');

  /// Se a primeira memória de instruções pode ficar dentro do Core com as
  /// seguintes no barramento.
  bool get onchipFirstWithBus =>
      _map(json['limits'])['onchip_first_with_bus'] == true;

  /// Se cada memória de dados pode ter a `base` própria, em qualquer ordem
  /// (`limits.data_free_base`). Ausente: os dados são contíguos e só a
  /// primeira tem `base`.
  bool get dataFreeBase => _map(json['limits'])['data_free_base'] == true;

  /// Se o Tools aceita buracos entre as memórias de dados
  /// (`limits.data_holes`).
  bool get dataHoles => _map(json['limits'])['data_holes'] == true;

  /// Se o Tools leva um projeto para outra placa (`project migrate`).
  bool get canMigrate => _strings(json['features']).contains('project.migrate');

  /// Se o Tools aceita o `pins` dos periféricos.
  bool get peripheralPins => _map(json['limits'])['peripheral_pins'] == true;

  /// O múltiplo dos bancos A/B numa memória que não se apaga
  /// (`limits.bank_step_bytes`). Ausente: setores de 4K.
  int? get bankStepBytes => _map(json['limits'])['bank_step_bytes'] as int?;
  int? get romMultiple => _map(json['limits'])['instr_multiple_bytes'] as int?;
  int? get ramMultiple => _map(json['limits'])['data_multiple_bytes'] as int?;

  BoardInfo? board(String? name) =>
      boards.where((b) => b.name == name).firstOrNull;
  TargetInfo? target(String name) =>
      targets.where((t) => t.name == name).firstOrNull;
}

class Region {
  Region(this.json);

  final Map<String, dynamic> json;

  String get name => '${json['name']}';
  String? get kind => _text(json['kind']);
  String get base => '${json['base']}';
  int get sizeBytes => json['size_bytes'] as int? ?? 0;
}

/// Uma memória como o Tools a resolveu (`resolved.memories[]`).
class ResolvedMemory {
  ResolvedMemory(this.json);

  final Map<String, dynamic> json;

  /// `instructions` ou `data`.
  String get side => '${json['side']}';

  /// A posição na lista `memory.<side>`.
  int get index => json['index'] as int? ?? 0;
  String get type => '${json['type']}';
  int? get base => parseAddress(json['base']);

  /// O fim, exclusivo: o primeiro endereço depois da memória.
  int? get end => parseAddress(json['end']);
  int get sizeBytes => json['size_bytes'] as int? ?? 0;
  bool? get onBus => json['on_bus'] as bool?;
}

/// Um buraco do mapa (`resolved.holes`): lê zero e descarta a escrita.
class ResolvedHole {
  ResolvedHole(this.base, this.sizeBytes);

  final int base;
  final int sizeBytes;
  int get end => base + sizeBytes;
}

/// Quem guarda o quê entre as memórias de dados (`resolved.data_roles`); as
/// posições são as de `memory.data`.
class DataRoles {
  DataRoles(this.json);

  final Map<String, dynamic> json;

  /// A que guarda `tohost`, `fromhost`, `stdout` e a pilha.
  int? get hostWordsAndStack => json['host_words_and_stack'] as int?;

  /// A que tem a cache de dados.
  int? get cache => json['cache'] as int?;

  /// A que a busca de instruções lê; null com o `fetch` desligado.
  int? get fetch => json['fetch'] as int?;
}

/// Um endereço escrito como `0x80001000` (ou número); null quando não é.
int? parseAddress(Object? value) {
  if (value is int) return value;
  if (value is! String) return null;
  final text = value.trim().toLowerCase();
  return text.startsWith('0x')
      ? int.tryParse(text.substring(2), radix: 16)
      : int.tryParse(text);
}

/// `platform show`.
class PlatformView {
  PlatformView(this.json, [this.toolsVersion = '']);

  final Map<String, dynamic> json;

  /// A versão do Tools que respondeu.
  final String toolsVersion;

  String get platform => '${json['platform'] ?? ''}';
  String get revision => '${json['revision'] ?? ''}';
  String get target => '${json['target'] ?? 'fpga'}';
  String? get board => _text(json['board']);
  String? get profile => _text(json['profile']);
  Map<String, dynamic> get document => _map(json['document']);

  /// O que a migração de um projeto deixou para resolver.
  List<MigrationItem> get pending =>
      MigrationItem.list(_map(json['migration'])['pending']);

  /// A placa de onde o projeto foi migrado; null num projeto que não foi.
  String? get migratedFrom =>
      _text(_map(_map(json['migration'])['from'])['board']);
  List<Region> get regions => [
    for (final r in _maps(_map(json['resolved'])['regions'])) Region(r),
  ];
  List<Region> get peripherals => [
    for (final r in _maps(_map(json['resolved'])['peripherals'])) Region(r),
  ];

  /// Cada memória resolvida; vazio num Tools que não informa
  /// `resolved.memories`.
  List<ResolvedMemory> get memories => [
    for (final m in _maps(_map(json['resolved'])['memories']))
      ResolvedMemory(m),
  ];

  /// Os buracos de um lado (`instructions` ou `data`), em ordem de endereço.
  List<ResolvedHole> holes(String side) {
    final holes = _map(_map(json['resolved'])['holes'])[side];
    return [
      if (holes is List)
        for (final h in holes)
          if (h is Map && parseAddress(h['base']) != null)
            ResolvedHole(
              parseAddress(h['base'])!,
              h['size_bytes'] as int? ?? 0,
            ),
    ];
  }

  /// Os papéis das memórias de dados; null num Tools que não os informa.
  DataRoles? get dataRoles {
    final roles = _map(json['resolved'])['data_roles'];
    return roles is Map<String, dynamic> ? DataRoles(roles) : null;
  }
}

/// `platform apply`.
class ApplyResult {
  ApplyResult(this.json);

  final Map<String, dynamic> json;

  bool get applied => json['applied'] == true;
  String get revision => '${json['revision'] ?? ''}';
  Map<String, dynamic> get document => _map(json['document']);

  /// Os caminhos que o Tools atualizou por decorrência.
  List<List<Object?>> get derived => [
    for (final p in json['derived'] as List? ?? const [])
      if (p is List) List<Object?>.from(p),
  ];
  List<String> get files => _strings(json['files']);

  /// As pendências da migração que continuam abertas.
  List<MigrationItem> get pending => MigrationItem.list(json['pending']);
}

/// Um jeito de resolver uma pendência, como o Tools o oferece.
class MigrationOption {
  MigrationOption(this.json);

  final Map<String, dynamic> json;

  String get id => '${json['id']}';
  String get label => '${json['label']}';

  /// As operações do `apply`; null pede que a pessoa edite o projeto.
  List<Change>? get changes => json['changes'] is List
      ? [for (final c in _maps(json['changes'])) Change.fromJson(c)]
      : null;

  /// O bloco de onde a edição parte.
  Map<String, dynamic> get value => _map(json['value']);
}

/// O que o `project migrate` não levou sozinho.
class MigrationItem {
  MigrationItem(this.json);

  static List<MigrationItem> list(Object? value) => [
    for (final item in _maps(value)) MigrationItem(item),
  ];

  final Map<String, dynamic> json;

  String get id => '${json['id']}';
  String get code => '${json['code']}';

  /// `error`, `warning` ou `note`.
  String get severity => '${json['severity']}';

  /// Impede a geração do hardware.
  bool get blocking => json['blocking'] == true;
  String get message => '${json['message']}';

  /// Onde no documento da plataforma; vazio fora dele.
  List<Object> get path => [
    if (json['path'] case final List<dynamic> keys)
      for (final key in keys) key as Object,
  ];
  List<MigrationOption> get options => [
    for (final o in _maps(json['options'])) MigrationOption(o),
  ];
}

/// `project migrate`.
class MigrationResult {
  MigrationResult(this.json);

  final Map<String, dynamic> json;

  String get project => '${json['project'] ?? ''}';
  String get board => '${json['board'] ?? ''}';
  bool get created => json['created'] == true;
  bool get generated => json['generated'] == true;
  List<MigrationItem> get pending => MigrationItem.list(json['pending']);
  Map<String, dynamic> get _carried => _map(json['carried']);
  List<String> get extensions => _strings(_carried['extensions']);
  List<Map<String, dynamic>> get memories => _maps(_carried['memories']);
  List<String> get peripherals => _strings(_carried['peripherals']);
  List<String> get software => _strings(_carried['software']);
  String get console => '${_carried['console'] ?? ''}';
}

/// A resposta do `new-project --spec`.
class NewProjectResult {
  NewProjectResult(this.json);

  final Map<String, dynamic> json;

  String get project => '${json['project'] ?? ''}';
  String get slug => '${json['slug'] ?? ''}';
}

/// Uma macro do projeto ASIC, ou uma caixa-preta encontrada na netlist.
class AsicMacro {
  AsicMacro(this.json);

  final Map<String, dynamic> json;

  String get name => '${json['name']}';
  int? get instances => json['instances'] as int?;
  Map<String, dynamic> get generics => _map(json['generics']);
}

/// `asic generate`.
class AsicFiles {
  AsicFiles(this.json);

  final Map<String, dynamic> json;

  String get top => '${json['top'] ?? ''}';

  /// O papel de cada arquivo escrito (`top`, `sdc`...) e o caminho dele.
  Map<String, dynamic> get files => _map(json['files']);
  List<String> get sources => _strings(json['sources']);
  List<AsicMacro> get macros => [
    for (final m in _maps(json['macros'])) AsicMacro(m),
  ];
}

/// Os bits sem reset de um sinal.
class InitItem {
  InitItem(this.json);

  final Map<String, dynamic> json;

  String get signal => '${json['signal']}';
  int get bits => json['bits'] as int? ?? 0;

  /// O sinal tem valor inicial no VHDL, que um ASIC ignora.
  bool get init => json['init'] == true;
}

/// `asic check`. Sem síntese (topo velho, fonte recusada) os números faltam.
class AsicReport {
  AsicReport(this.json);

  final Map<String, dynamic> json;

  bool get passed => json['passed'] == true;
  String get top => '${json['top'] ?? ''}';
  String? get simulation => _text(json['simulation']);
  String? get netlist => _text(json['netlist']);
  String? get report => _text(json['report']);
  List<AsicMacro> get macros => [
    for (final m in _maps(json['macros'])) AsicMacro(m),
  ];
  List<AsicMacro> get blackBoxes => [
    for (final m in _maps(json['black_boxes'])) AsicMacro(m),
  ];
  int? get cells => json['cells'] as int?;
  Map<String, dynamic> get cellTypes => _map(json['cell_types']);
  int? get flipFlopBits => json['flip_flop_bits'] as int?;
  int? get multipliers => json['multipliers'] as int?;

  /// Null quando a síntese não rodou.
  Map<String, dynamic>? get initValues =>
      json['init_values'] as Map<String, dynamic>?;
  List<InitItem> get initItems => [
    for (final i in _maps(initValues?['items'])) InitItem(i),
  ];
  List<Map<String, dynamic>> get inferredMemories =>
      _maps(json['inferred_memories']);
}
