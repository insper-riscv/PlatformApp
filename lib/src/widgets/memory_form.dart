/// A página de memória: o barramento de endereços, a memória de
/// inicialização e as memórias de instruções e de dados, com o tipo de cada
/// uma e as caches. Os tipos vêm do `memory_support` do `describe`, os valores
/// do `platform.yaml` e quem confere é o Tools.
library;

import 'package:material_ui/material_ui.dart';

import '../memory_types.dart';
import '../tools/changes.dart';
import '../tools/models.dart';
import 'auto_address.dart';
import 'chip_split_card.dart';
import 'columns.dart';

/// As potências de dois de 512 B a 128 MB.
final _bootSizes = [
  for (var bytes = 512; bytes <= 128 << 20; bytes <<= 1)
    bytes >= 1 << 20
        ? '${bytes >> 20}M'
        : bytes >= 1024
        ? '${bytes >> 10}K'
        : '$bytes',
];

/// Uma opção do seletor: o `type` do `platform.yaml` e, na memória simulada,
/// o `storage`. A chave é o `type`, ou `lut` para a simulada em LUTs.
const _choices = {
  'onchip': (
    type: 'onchip',
    label: 'Em blocos de RAM, dentro do Core',
    text:
        'Usa os blocos de RAM da FPGA (não as LUTs), ligados direto ao Core, '
        'sem atraso e sem cache própria.',
  ),
  'onchip-lut': (
    type: 'onchip',
    label: 'Em LUTs, dentro do Core',
    text:
        'Usa as LUTs da FPGA em vez dos blocos de RAM, ligadas direto ao Core, '
        'sem atraso e sem cache própria. Cabem poucos KB: o que cabe é '
        'conferido em Conferir.',
  ),
  'emulated': (
    type: 'emulated',
    label: 'Em blocos de RAM, no barramento',
    text:
        'Usa os blocos de RAM da FPGA, fora do Core (no barramento), e imita '
        'o atraso de um chip.',
  ),
  'lut': (
    type: 'emulated',
    label: 'Em LUTs, no barramento',
    text:
        'Usa as LUTs da FPGA em vez dos blocos de RAM, fora do Core (no '
        'barramento), e imita o atraso de um chip. Cabem poucos KB: o que '
        'cabe é conferido em Conferir.',
  ),
  'flash': (
    type: 'flash',
    label: 'FLASH NOR',
    text: 'O programa fica no chip de FLASH.',
  ),
  'sdram': (type: 'sdram', label: 'SDRAM', text: 'O chip de SDRAM da placa.'),
  'sram': (type: 'sram', label: 'SRAM', text: 'O chip de SRAM da placa.'),
};

/// Os grupos do seletor, na ordem.
const _groups = {
  'RAM interna do Core': ['onchip', 'onchip-lut'],
  'Memória simulada na FPGA': ['emulated', 'lut'],
  'Chips da placa': ['flash', 'sdram', 'sram'],
};

const _severalInstructions =
    '• A primeira vem colada na BOOT. As seguintes começam onde a anterior '
    'termina, ou no endereço escrito.\n'
    '• O boot e os bancos A/B ficam na primeira; a cache, na primeira que está '
    'no barramento.\n'
    '• Todas ficam antes dos dados no mapa: se preciso, a RAM é empurrada.\n'
    '• Carregar um programa na placa já gravada pode ser recusado quando ele '
    'passa do que se grava em execução.';

const _severalData =
    '• Os dados ficam em endereços seguidos, na ordem da lista.\n'
    '• A cache é uma só, na primeira que não é de dentro do Core.\n'
    '• A última guarda stdout, tohost, fromhost e a pilha.';

const _severalFreeData =
    '• Cada memória tem o endereço que você escrever; vazio, ela segue a '
    'anterior da lista. A ordem da lista não precisa ser a do mapa.\n'
    '• Pode haver buracos entre elas: leem zero e descartam escritas, sem '
    'recusa. Sobreposição e endereço que não é múltiplo de 1K o Tools recusa.\n'
    '• A cache é uma só, na primeira da lista que não é de dentro do Core.\n'
    '• stdout, tohost, fromhost e a pilha ficam na de maior endereço.';

/// O nome de um tipo nas frases.
String _label(String type) => _choices[type]?.label ?? type;

class MemoryForm extends StatelessWidget {
  const MemoryForm({
    super.key,
    required this.pending,
    required this.onChanged,
    required this.hasBoard,
    this.board,
    this.revision = 0,
    this.hasDecoder = true,
    this.lutStorage = false,
    this.onchipLutStorage = false,
    this.bootLutStorage = false,
    this.onchipWithBus = false,
    this.freeDataBase = false,
    this.bankStep,
    this.resolved,
  });

  /// Se o Tools deixa cada memória de dados ter a `base` própria
  /// (`limits.data_free_base`). Sem isso os dados são contíguos e só a
  /// primeira mostra o endereço.
  final bool freeDataBase;

  /// O múltiplo dos bancos A/B numa memória que não se apaga
  /// (`limits.bank_step_bytes`). Ausente: o Tools pede setores de 4K.
  final int? bankStep;

  /// O `platform show` do arquivo salvo, com o mapa que o Tools resolveu. Só
  /// vale enquanto não há alteração pendente.
  final PlatformView? resolved;

  /// Se o `describe` diz que o Tools monta a memória simulada em LUTs.
  final bool lutStorage;

  /// Se o `describe` diz que o Tools monta a RAM de dentro do Core em LUTs
  /// (`limits.onchip_storage`).
  final bool onchipLutStorage;

  /// Se o `describe` diz que o Tools monta a BOOT_MEMORY em LUTs
  /// (`limits.boot_storage`).
  final bool bootLutStorage;

  /// Se o Tools aceita a primeira memória dentro do Core com outras no
  /// barramento (`limits.onchip_first_with_bus`).
  final bool onchipWithBus;

  /// Se a base do projeto tem o decodificador que várias memórias pedem.
  final bool hasDecoder;

  final PendingDocument pending;
  final VoidCallback onChanged;

  /// Os alvos sem placa não têm cache nem bancos A/B.
  final bool hasBoard;

  /// A placa do projeto; sem ela o tipo das memórias só é mostrado.
  final BoardInfo? board;

  /// Muda quando o documento é alterado fora do formulário, para os campos
  /// nascerem de novo.
  final int revision;

  MemorySupport? get _support => board?.memorySupport;

  void _set(List<Object> path, Object? value) {
    pending.set(path, value);
    onChanged();
  }

  /// Um campo que muda o lugar ou o tamanho de uma memória.
  void _arranged() {
    if (board != null) arrange(pending, board!);
    onChanged();
  }

  Widget _field(
    String key,
    String label,
    List<Object> path, {
    String? helper,
    bool number = false,
    VoidCallback? after,
  }) => TextFormField(
    key: ValueKey(key),
    initialValue: '${valueAt(pending.current, path) ?? ''}',
    decoration: InputDecoration(
      labelText: label,
      helperText: helper,
      helperMaxLines: 3,
    ),
    onChanged: (text) {
      final value = text.trim();
      if (value.isEmpty) return;
      pending.set(path, number ? int.tryParse(value) ?? value : value);
      after?.call();
      onChanged();
    },
  );

  /// O tamanho de uma memória. Num chip da placa, o campo diz a capacidade
  /// dele e acusa o que passa dela, sem mudar o que foi escrito.
  Widget _size(String side, int index, String type) {
    final board = this.board;
    final chip = board == null ? null : chipBytes(board, type);
    final capacity = chip == null ? null : chipCapacityText(chip);
    // Só a primeira memória de instruções leva os bancos A/B.
    final banked = side == 'instructions' && index == 0 && _banked;
    final notes = [
      if (capacity != null) 'O chip desta placa tem $capacity.',
      if (banked)
        'Com os bancos A/B o mínimo é ${sizeText(2 * _bankStep)}, em '
            'múltiplos de ${sizeText(_bankStep)}: o app ajusta.',
    ];
    return TextFormField(
      key: ValueKey('size-$side-$index'),
      initialValue:
          '${valueAt(pending.current, ['memory', side, index, 'size']) ?? ''}',
      decoration: InputDecoration(
        labelText: 'Tamanho (ex.: 64K)',
        helperText: notes.isEmpty ? null : notes.join(' '),
        helperMaxLines: 3,
      ),
      autovalidateMode: AutovalidateMode.always,
      validator: (text) {
        final bytes = parseBytes(text?.trim());
        return chip != null && bytes != null && bytes > chip
            ? 'Passa do chip: o desta placa tem $capacity.'
            : null;
      },
      onChanged: (text) {
        final value = text.trim();
        if (value.isEmpty) return;
        pending.set(['memory', side, index, 'size'], value);
        if (banked) _fitBankSize();
        _arranged();
      },
    );
  }

  /// Os tipos que a memória pode passar a ter; vazio só mostra o dela.
  List<String> _offered(String side, int index) {
    final board = this.board;
    if (board == null) return const [];
    // Sem o decodificador só dá para remover as memórias que sobram.
    if (memoriesOf(pending.current, side).length > 1 && !hasDecoder) {
      return const [];
    }
    return offeredTypes(
      board,
      pending.current,
      side,
      index,
      onchipWithBus: onchipWithBus,
    );
  }

  void _choose(String side, int index, String choice) {
    final type = _choices[choice]?.type ?? choice;
    setMemoryType(pending, board!, side, type, index: index);
    if (type == 'emulated' || type == 'onchip') {
      setStorage(
        pending,
        board!,
        side,
        index,
        choice == 'lut' || choice == 'onchip-lut' ? 'lut' : null,
      );
    }
    if (side == 'instructions' && index == 0) _fitBankSize();
    onChanged();
  }

  /// Se [type] pode ser feito em LUTs: o `limits` do `describe` e, quando o
  /// Tools o informa, o `storage` da placa.
  bool _lutOffered(String side, String type) {
    final global = switch (type) {
      'emulated' => lutStorage,
      'onchip' => onchipLutStorage,
      _ => false,
    };
    return global && (_support?.side(side).type(type)?.lutAllowed ?? true);
  }

  /// O seletor, em grupos com título. Um grupo sem opção não aparece.
  Widget _type(BuildContext context, String side, int index, String type) {
    final offered = _offered(side, index);
    final lut =
        valueAt(pending.current, ['memory', side, index, 'storage']) == 'lut';
    final selected = !lut
        ? type
        : switch (type) {
            'emulated' => 'lut',
            'onchip' => 'onchip-lut',
            _ => type,
          };
    final choices = {
      for (final name in offered) ...[
        name,
        if (name == 'emulated' && _lutOffered(side, name)) 'lut',
        if (name == 'onchip' && _lutOffered(side, name)) 'onchip-lut',
      ],
      selected,
    };
    final small = Theme.of(context).textTheme.bodySmall;
    final text = _choices[selected]?.text;
    Widget chip(String name) => ChoiceChip(
      key: ValueKey(
        index == 0 ? 'type-$side-$name' : 'type-$side-$index-$name',
      ),
      avatar: const Icon(Icons.sd_storage_outlined, size: 18),
      label: Text(_label(name)),
      // A marca cobriria o ícone.
      showCheckmark: false,
      selected: name == selected,
      onSelected: offered.isEmpty ? null : (_) => _choose(side, index, name),
    );
    final known = _groups.values.expand((names) => names).toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final group in {
          ..._groups,
          'Outro': [
            for (final name in choices)
              if (!known.contains(name)) name,
          ],
        }.entries)
          if (group.value.any(choices.contains)) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: Text(
                group.key,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in group.value)
                  if (choices.contains(name)) chip(name),
              ],
            ),
          ],
        if (text != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 8),
            child: Text(text, style: small),
          ),
      ],
    );
  }

  /// O quanto cabe em LUTs nesta placa; é só ajuda, quem confere é o
  /// Conferir.
  String _logicCapacity(LogicSupport logic) {
    final estimate = logic.writableBytesEstimate;
    final total = logic.logicTotal;
    final unit = logic.logicUnit?.toUpperCase();
    final board = total == null ? '' : ' A placa tem $total ${unit ?? ''}.';
    return logic.mlab
        ? 'Em LUTs cabem poucos KB${estimate == null ? '' : ' (cerca de ${sizeText(estimate)} com escrita, em MLAB)'}.$board '
              'O Conferir diz se a memória cabe.'
        : 'Esta placa não tem MLAB: a memória em LUTs com escrita usa '
              'registradores da lógica e cabe muito pouco.$board O Conferir '
              'diz se a memória cabe.';
  }

  /// O que a pessoa precisa saber sobre a memória [index] no lugar dela.
  List<String> _warnings(String side, int index) {
    final memories = memoriesOf(pending.current, side);
    final memory = memories[index];
    final type = memory['type'];
    final lut = memory['storage'] == 'lut';
    final support = _support?.side(side).type(type);
    final logic = _support?.logic;
    final instructions = side == 'instructions';
    final gap = instructions ? instructionGap(pending.current, index) : 0;
    return [
      if (instructions && index == 0 && memories.length > 1 && type == 'onchip')
        'O núcleo busca direto nela. As seguintes começam no fim da janela '
            'de potência de dois que cobre a BOOT e esta memória.',
      if (instructions && index > 0 && support?.loader == 'first')
        'Não é gravada com a placa já ligada: este tipo só é gravado na '
            'primeira memória.'
            '${type == 'flash' ? '' : ' O conteúdo vai no bitstream: para mudar, recompile a FPGA.'}',
      if (gap > 0)
        'Há um intervalo de ${sizeText(gap)} sem memória antes desta: ele lê '
            'zero, e o programa é ligado só no trecho sem intervalos a partir '
            'da primeira.',
      if (!instructions && type == 'onchip')
        memories.length > 1
            ? 'Entre várias ela é um bloco sem espera atrás do decodificador, e '
                  'não a porta direta do núcleo.'
            : 'Sozinha, o núcleo a lê direto pela própria porta.',
      if (instructions && type == 'onchip' && memories.length == 1)
        'O núcleo busca direto nela.',
      if (lut && !instructions)
        'A JTAG não alcança memória em LUTs: testes na placa e carregar, ler '
            'ou zerar a RAM pedem blocos de RAM.',
      if (lut && logic != null) _logicCapacity(logic),
      if (lut &&
          instructions &&
          index == 0 &&
          logic?.firstInstructionsLoader == false)
        'Nesta placa a primeira memória de instruções em LUTs é só de '
            'leitura: o programa só muda gerando o bitstream de novo, '
            'recompile a FPGA.',
      if (!instructions &&
          !freeDataBase &&
          memories.length > 1 &&
          index == memories.length - 1)
        'Última de dados: guarda stdout, tohost, fromhost e a pilha.',
    ];
  }

  /// A cache do lado: fica na primeira memória que a aceita.
  Widget? _cache(String side, String name) {
    if (!hasBoard) return null;
    final memories = memoriesOf(pending.current, side);
    final support = _support?.side(side);
    final index = memories.indexWhere(
      (m) => support?.type(m['type'])?.cache ?? m['type'] != 'onchip',
    );
    if (index < 0) return null;
    final path = <Object>['memory', side, index, 'cache'];
    final cache = valueAt(pending.current, path);
    final on = cache is Map;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: ValueKey('cache-$side-$index'),
          contentPadding: EdgeInsets.zero,
          title: Text('Cache de $name'),
          subtitle: index == 0
              ? null
              : Text('Fica na memória ${index + 1}, a primeira no barramento.'),
          value: on,
          onChanged: (enabled) {
            // Desligar guarda o valor e ligar o devolve: nada volta sozinho.
            setCache(pending, side, index, enabled);
            onChanged();
          },
        ),
        if (on)
          _field(
            'cache-size-$side-$index',
            'Tamanho da cache, em bits',
            [...path, 'size_bits'],
            number: true,
            after: () => rememberCache(pending, side),
          ),
      ],
    );
  }

  /// Os bancos A/B. O Tools calcula os dois e o que depende deles, então a
  /// chave só diz se `instr_banks.banks` existe.
  Widget _banks() {
    const path = <Object>['instr_banks', 'banks'];
    final on = valueAt(pending.current, path) != null;
    return SwitchListTile(
      key: const ValueKey('flash-banks'),
      contentPadding: EdgeInsets.zero,
      title: const Text('Bancos A/B'),
      subtitle: Text(
        on
            ? 'Uma atualização grava um banco e mantém o outro. O programa '
                  'precisa caber em um banco.'
            : 'O programa usa toda a memória de instruções e o boot salta '
                  'direto para ele.',
      ),
      value: on,
      onChanged: (enabled) {
        // Só esta chave muda: o resto de `flash` é do que a pessoa editou.
        // Voltar ao estado salvo não deixa alteração nenhuma.
        pending.revert(path);
        if (enabled != (pending.savedAt(path) != null)) {
          enabled ? pending.set(path, 'auto') : pending.delete(path);
        }
        // Uma BOOT menor que 4K muda onde a primeira memória começa.
        final boot = _bootEnd;
        if (boot != null && boot < 4096) _moveFirst(_glued(boot));
        _fitBankSize();
        _arranged();
      },
    );
  }

  /// O setor dos bancos: a NOR e o `sector_bytes` escrito apagam em setores;
  /// nas demais memórias vale o múltiplo que o Tools informa.
  int get _bankStep {
    final step = bankStep;
    final memory = valueAt(pending.current, ['memory', 'instructions', 0]);
    if (memory is! Map) return 4096;
    final sector = parseBytes(memory['sector_bytes']);
    if (sector != null && sector > 0) return sector;
    const neverErased = {'onchip', 'sdram', 'sram', 'emulated'};
    return step != null && neverErased.contains(memory['type']) ? step : 4096;
  }

  /// Com os bancos A/B o tamanho da primeira memória de instruções é no mínimo
  /// de dois setores e múltiplo do setor; o que o Tools recusaria o app já
  /// ajusta.
  void _fitBankSize() {
    if (!_banked) return;
    const path = <Object>['memory', 'instructions', 0, 'size'];
    final bytes = parseBytes(valueAt(pending.current, path));
    if (bytes == null) return;
    final step = _bankStep;
    final least = bytes < 2 * step ? 2 * step : bytes;
    final fitted = (least + step - 1) ~/ step * step;
    if (fitted != bytes) pending.set(path, sizeText(fitted));
  }

  static const _bootStoragePath = <Object>['memory', 'boot', 'storage'];

  /// Se a BOOT_MEMORY pode ficar em LUTs: o `limits` do `describe` e, quando o
  /// Tools o informa, a placa.
  bool get _bootLutOffered =>
      bootLutStorage && (_support?.bootLutAllowed ?? true);

  /// A escolha discreta de onde a BOOT_MEMORY fica. Em blocos de RAM não se
  /// escreve nada.
  Widget _bootStorage(bool inLut) {
    final logic = _support?.logic;
    return SwitchListTile(
      key: const ValueKey('boot-lut'),
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: const Text('Guardar a BOOT_MEMORY em LUTs'),
      subtitle: Text(
        inLut
            ? 'Em LUTs, em vez dos blocos de RAM. O conteúdo só muda gerando '
                  'o bitstream de novo${logic == null || logic.mlab ? '' : ', e esta placa não tem MLAB: cabe muito pouco'}. '
                  'O Conferir diz se cabe.'
            : 'Em blocos de RAM da FPGA, o padrão.',
      ),
      value: inLut,
      onChanged: (enabled) {
        pending.revert(_bootStoragePath);
        if (enabled != (pending.savedAt(_bootStoragePath) == 'lut')) {
          enabled
              ? pending.set(_bootStoragePath, 'lut')
              : pending.delete(_bootStoragePath);
        }
        onChanged();
      },
    );
  }

  static const _romBase = <Object>['memory', 'instructions', 0, 'base'];

  /// Onde a BOOT_MEMORY termina; null sem ela.
  int? get _bootEnd =>
      parseBytes(valueAt(pending.current, ['memory', 'boot', 'size']));

  /// Se a FLASH é dividida nos bancos A e B.
  bool get _banked =>
      valueAt(pending.current, ['instr_banks', 'banks']) != null;

  /// Onde a primeira memória de instruções começa: colada na BOOT.
  int _glued(int boot) => gluedInstructionBase(boot, banked: _banked);

  /// Põe a primeira memória em [address]; o que já era do arquivo não vira
  /// alteração.
  void _moveFirst(int address) {
    if (parseBytes(valueAt(pending.current, _romBase)) == null) return;
    pending.revert(_romBase);
    if (parseBytes(pending.savedAt(_romBase)) != address) {
      pending.set(_romBase, addressText(address));
    }
    board != null ? arrange(pending, board!) : pushData(pending);
  }

  /// O endereço da primeira memória, que segue o tamanho da BOOT.
  Widget _gluedBase(Map<dynamic, dynamic> memory) {
    final boot = _bootEnd!;
    final glued = _glued(boot);
    final base = parseBytes(memory['base']);
    return AutoAddressField(
      id: 'instructions-0',
      initial: '${memory['base'] ?? addressText(glued)}',
      readOnly: true,
      helper: [
        'Colada na BOOT_MEMORY: muda junto com o tamanho dela.',
        if (_banked && boot < 4096) 'Com os bancos A/B ela começa em 4K.',
        if (base != null && base != glued)
          'O arquivo deixa um intervalo; o lápis a cola de novo.',
      ].join(' '),
      onChanged: (value) {
        pending.revert(_romBase);
        pending.set(_romBase, value);
        onChanged();
      },
    );
  }

  /// O endereço de uma memória que não é a primeira de instruções: vazio a
  /// deixa colada na anterior da lista (nos dados, a primeira sem endereço
  /// começa onde o Tools a põe). Quem diz se o endereço vale é o Tools.
  Widget _freeBase(
    String side,
    int index,
    int? at,
    Map<dynamic, dynamic> memory,
  ) {
    final path = <Object>['memory', side, index, 'base'];
    final first = side == 'data' && index == 0;
    return AutoAddressField(
      key: ValueKey('address-$side-$index'),
      id: '$side-$index',
      initial: '${memory['base'] ?? ''}',
      label: first
          ? 'Endereço inicial (vazio: 0x40000000, ou depois das instruções)'
          : 'Endereço inicial (vazio: logo depois da anterior)',
      helper: memory['base'] == null && at != null
          ? 'Começa em ${addressText(at)}.'
          : side == 'data'
          ? 'Múltiplo de 1K, sem sobrepor outra memória. O Tools reajusta o '
                'que depende dele.'
          : 'Múltiplo de 1K, acima da primeira. O Tools confere.',
      onChanged: (value) {
        pending.revert(path);
        value.isEmpty ? pending.delete(path) : pending.set(path, value);
        _arranged();
      },
    );
  }

  /// O que o Tools resolveu, enquanto o que está na tela é o arquivo salvo.
  PlatformView? get _fresh {
    final view = resolved;
    return view == null || pending.dirty || view.memories.isEmpty ? null : view;
  }

  /// As memórias de [side] no mapa, na ordem da lista.
  List<MemorySlot> _slots(String side) => memorySlots(
    pending.current,
    side,
    resolved: _fresh?.memories ?? const [],
    freeData: freeDataBase && side == 'data',
  );

  /// Os buracos de [side]: os do Tools quando o arquivo está salvo, senão os
  /// calculados do que está na tela.
  List<ResolvedHole> _holes(String side, List<MemorySlot> slots) =>
      _fresh != null ? _fresh!.holes(side) : holesBetween(slots);

  String _hole(ResolvedHole hole) =>
      'Buraco de ${addressText(hole.base)} a ${addressText(hole.end)}: lê '
      'zero e descarta escritas, sem recusa.';

  /// O que a memória [index] de dados guarda, quando há mais de uma.
  String? _roles(int index, DataRoles roles) {
    final parts = [
      if (roles.hostWordsAndStack == index)
        'guarda stdout, tohost, fromhost e a pilha',
      if (roles.cache == index) 'tem a cache de dados',
      if (roles.fetch == index) 'é lida pela busca de instruções (fetch)',
    ];
    return parts.isEmpty ? null : 'Esta memória ${parts.join('; ')}.';
  }

  /// O mapa de endereços de [side], em ordem de endereço, com os buracos
  /// entre as memórias. Só quando há mais de uma.
  Widget? _addressMap(BuildContext context, String side, String title) {
    final slots = _slots(side);
    if (slots.length < 2) return null;
    final holes = _holes(side, slots);
    final lines = <(int, String)>[
      for (final slot in slots)
        if (slot.base != null)
          (
            slot.base!,
            '${addressText(slot.base!)} a '
                '${slot.end == null ? '?' : addressText(slot.end!)}  '
                '${side == 'data' ? 'Dados' : 'Instruções'} '
                '${slot.index + 1} (${slot.type}'
                '${slot.size == null ? '' : ', ${sizeText(slot.size!)}'})',
          ),
      for (final hole in holes)
        (
          hole.base,
          '${addressText(hole.base)} a ${addressText(hole.end)}  '
              '(buraco: lê zero)',
        ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final small = Theme.of(context).textTheme.bodySmall;
    return Padding(
      key: ValueKey('address-map-$side'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Mapa de endereços: $title (o fim não entra)', style: small),
          for (final line in lines)
            Text(
              line.$2,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
        ],
      ),
    );
  }

  /// Muda o tamanho da BOOT. Ela começa em zero e a primeira memória de
  /// instruções vem colada nela.
  void _bootSize(String? size) {
    final bytes = parseBytes(size);
    if (bytes == null) return;
    const boot = <Object>['memory', 'boot', 'size'];
    pending.revert(boot);
    pending.set(boot, size);
    if (parseBytes(valueAt(pending.current, _romBase)) != null) {
      _moveFirst(_glued(bytes));
    }
    onChanged();
  }

  List<Widget> _side(
    BuildContext context,
    String side,
    String title,
    String name,
    List<ChipSplit> splits, {
    Widget? banks,
  }) {
    final list = valueAt(pending.current, ['memory', side]);
    if (list is! List) return const [];
    final instructions = side == 'instructions';
    final bases = memoryBases(pending.current, side);
    final small = Theme.of(context).textTheme.bodySmall;
    final one = instructions ? 'instruction' : 'data';
    final free = freeDataBase && !instructions;
    final slots = free ? _slots(side) : const <MemorySlot>[];
    final holes = free ? _holes(side, slots) : const <ResolvedHole>[];
    final roles = free && list.length > 1
        ? (_fresh?.dataRoles ?? computedDataRoles(pending.current, slots))
        : null;
    return [
      ..._header(context, side, title, list.length),
      // O que vale para o lado inteiro vem antes das memórias.
      ?banks,
      ?_cache(side, name),
      for (var i = 0; i < list.length; i++)
        if (list[i] case final Map<dynamic, dynamic> memory) ...[
          if (list.length > 1)
            Row(
              children: [
                Expanded(child: _title(context, 'Memória ${i + 1}')),
                // A primeira nunca sai: o boot e a cache partem dela.
                if (i > 0 && board != null)
                  IconButton(
                    key: ValueKey('remove-$one-$i'),
                    tooltip: 'Remover a memória ${i + 1}',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () {
                      removeMemory(pending, board!, side, i);
                      onChanged();
                    },
                  ),
              ],
            ),
          if (memory['type'] != null)
            _type(context, side, i, '${memory['type']}'),
          for (final warning in [
            ..._warnings(side, i),
            if (roles != null) ?_roles(i, roles),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline, size: 16),
                  const SizedBox(width: 6),
                  Expanded(child: Text(warning, style: small)),
                ],
              ),
            ),
          if (instructions && i == 0 && _bootEnd != null) ...[
            _gluedBase(memory),
            const SizedBox(height: 12),
          ] else if (instructions && i > 0) ...[
            _freeBase(
              'instructions',
              i,
              i < bases.length ? bases[i] : null,
              memory,
            ),
            const SizedBox(height: 12),
          ] else if (free) ...[
            // Empurrada pelas instruções, a base nasce de novo no campo.
            KeyedSubtree(
              key: ValueKey('pushed-$side-$i-${pushedBase(pending)}'),
              child: _freeBase(
                side,
                i,
                i < slots.length ? slots[i].base : null,
                memory,
              ),
            ),
            for (final hole in holes)
              if (i < slots.length && hole.end == slots[i].base)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    key: ValueKey('hole-$side-$i'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.more_horiz, size: 16),
                      const SizedBox(width: 6),
                      Expanded(child: Text(_hole(hole), style: small)),
                    ],
                  ),
                ),
            const SizedBox(height: 12),
          ] else if (i == 0 && memory['base'] != null) ...[
            // Empurrada pelas instruções, a base nasce de novo no campo.
            KeyedSubtree(
              key: ValueKey('pushed-${pushedBase(pending)}'),
              child: AutoAddressField(
                id: '$side-$i',
                initial: '${memory['base']}',
                label: 'Endereço inicial (ex.: 0x40000000)',
                helper:
                    'O Tools reajusta o que depende dele e recusa '
                    'sobreposição.',
                onChanged: (value) {
                  if (value.isEmpty) return;
                  pending.set(['memory', side, i, 'base'], value);
                  _arranged();
                },
              ),
            ),
            const SizedBox(height: 12),
          ] else if (i < bases.length && bases[i] != null) ...[
            Text(
              'Começa em ${addressText(bases[i]!)}, logo depois da anterior.',
              style: small,
            ),
            const SizedBox(height: 8),
          ],
          // Os dois lados de um chip dividido se escrevem num lugar só.
          if (splits
                  .where((s) => (instructions ? s.index : s.dataIndex) == i)
                  .firstOrNull
              case final split?)
            Text(
              'Tamanho: ${memory['size']}. Mude em Divisão da '
              '${split.type.toUpperCase()}, abaixo.',
              key: ValueKey('split-note-$side${i == 0 ? '' : '-$i'}'),
            )
          else
            _size(side, i, '${memory['type']}'),
        ],
      if (freeDataBase) ?_addressMap(context, side, title),
    ];
  }

  /// O título do lado, com o botão de mais uma memória à direita, e as notas
  /// sobre ter várias logo abaixo. O botão fica aqui, e não depois da
  /// configuração, para ficar claro que há como ter mais de uma. Só em projeto
  /// de placa.
  List<Widget> _header(
    BuildContext context,
    String side,
    String title,
    int count,
  ) {
    final board = this.board;
    if (!hasBoard || board == null) return [_title(context, title)];
    final instructions = side == 'instructions';
    final small = Theme.of(context).textTheme.bodySmall;
    Widget note(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text, style: small),
    );
    final support = _support?.side(side);
    if (support == null) {
      return [
        _title(context, title),
        if (instructions)
          note(
            'Esta versão do Tools não informa que memórias a placa aceita: o '
            'tipo não pode ser trocado aqui. Atualize a imagem dev_tools.',
          ),
      ];
    }
    final possible =
        hasDecoder &&
        canAddMemory(
          board,
          pending.current,
          side,
          onchipWithBus: onchipWithBus,
        );
    final combined = [
      for (final type in support.types)
        if (type.combined) _label(type.type),
    ];
    return [
      Row(
        children: [
          Expanded(child: _title(context, title)),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: OutlinedButton.icon(
              key: ValueKey(
                instructions ? 'add-instruction-memory' : 'add-data-memory',
              ),
              onPressed: possible
                  ? () {
                      addMemory(
                        pending,
                        board,
                        side,
                        onchipWithBus: onchipWithBus,
                      );
                      onChanged();
                    }
                  : null,
              icon: const Icon(Icons.add),
              label: Text(
                instructions ? 'memória de instruções' : 'memória de dados',
              ),
            ),
          ),
        ],
      ),
      if (!hasDecoder)
        note(
          'A cópia da Platform deste projeto ainda não tem o decodificador '
          'que várias memórias pedem.',
        )
      else if (!possible)
        note(
          'Para ter mais de uma, a primeira precisa combinar com outras: '
          '${combined.join(', ')}.',
        ),
      if (count > 1)
        note(
          instructions
              ? _severalInstructions
              : freeDataBase
              ? _severalFreeData
              : _severalData,
        ),
    ];
  }

  Widget _title(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );

  @override
  Widget build(BuildContext context) {
    pending.freeDataBase = freeDataBase;
    const boot = <Object>['memory', 'boot', 'size'];
    final bootSize = valueAt(pending.current, boot);
    final bootInLut = valueAt(pending.current, _bootStoragePath) == 'lut';
    // O barramento vai até o XLEN da base do núcleo: 64 em RV64.
    final xlen = valueAt(pending.current, ['core', 'type']) == 64 ? 64 : 32;
    // Uma troca de tipo muda outros campos, que precisam nascer de novo.
    final types = [
      for (final side in memorySides)
        [
          for (final m in memoriesOf(pending.current, side))
            '${m['type']}${m['storage'] ?? ''}',
        ].join(','),
    ].join(';');
    final splits = board == null
        ? const <ChipSplit>[]
        : chipSplits(pending.current, board!);
    // Numa janela larga, instruções à esquerda e dados à direita.
    final left = <Widget>[
      _title(context, 'Barramento de endereços (addr_t)'),
      TextFormField(
        key: const ValueKey('address-bits'),
        initialValue: '${pending.current['address_bits'] ?? 32}',
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: 'Largura do endereço, em bits',
          helperText:
              'Até $xlen, o XLEN da base. O mínimo é o que as memórias e os '
              'periféricos ocupam, e Conferir avisa. Menor que $xlen, o núcleo '
              'precisa de AccessFaults.',
          helperMaxLines: 3,
        ),
        autovalidateMode: AutovalidateMode.always,
        validator: (text) {
          final bits = int.tryParse(text?.trim() ?? '');
          return bits != null && bits >= 1 && bits <= xlen
              ? null
              : 'Use um número de 1 a $xlen.';
        },
        onChanged: (text) {
          final bits = int.tryParse(text.trim());
          if (bits == null) return;
          // 32 é o padrão: não precisa ser escrito.
          if (bits == 32 && pending.savedAt(['address_bits']) == null) {
            pending.delete(['address_bits']);
            onChanged();
          } else {
            _set(['address_bits'], bits);
          }
        },
      ),
      if (bootSize != null) ...[
        _title(context, 'Memória de inicialização (BOOT_MEMORY)'),
        DropdownButtonFormField<String>(
          key: const ValueKey('boot-size'),
          initialValue: '$bootSize',
          decoration: const InputDecoration(
            labelText: 'Tamanho',
            helperText:
                'Fica na memória interna da FPGA: o que não couber é recusado '
                'em Conferir. A primeira memória de instruções vem colada nela.',
            helperMaxLines: 3,
          ),
          items: [
            for (final size in {..._bootSizes, '$bootSize'})
              DropdownMenuItem(value: size, child: Text(size)),
          ],
          onChanged: _bootSize,
        ),
        if (_bootLutOffered || bootInLut) _bootStorage(bootInLut),
      ],
      ..._side(
        context,
        'instructions',
        'Memória de instruções',
        'instruções',
        splits,
        banks: hasBoard ? _banks() : null,
      ),
    ];
    return Column(
      key: ValueKey(
        'memory-form-$revision-$types-$bootSize-'
        '${valueAt(pending.current, _romBase)}',
      ),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SideBySide(
          left: left,
          right: _side(context, 'data', 'Memória de dados', 'dados', splits),
        ),
        for (final split in splits)
          ChipSplitCard(
            type: split.type,
            pending: pending,
            board: board!,
            onChanged: onChanged,
          ),
      ],
    );
  }
}
