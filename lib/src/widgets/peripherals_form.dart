/// A página de periféricos: cada um é um cartão com nome, tipo, endereço, os
/// campos do tipo, o agrupamento dos pinos e os pinos reais da placa.
library;

import 'package:material_ui/material_ui.dart';

import '../diagram.dart' show shortBytes;
import '../memory_types.dart' show parseBytes;
import '../peripheral_map.dart';
import '../tools/changes.dart';
import '../tools/models.dart';
import 'auto_address.dart';
import 'columns.dart';
import 'peripheral_dialog.dart';
import 'peripheral_labels.dart';
import 'pin_choices.dart';

(String, IconData, String) _describe(String key, Map<dynamic, dynamic> block) {
  final kind = block['kind'];
  final name = kind == 'gpio' ? block['role'] : kind ?? key;
  return peripheralKinds[name] ??
      ('${kind ?? key}', Icons.extension_outlined, '');
}

/// Quantas vezes os periféricos de um documento foram reorganizados: os
/// campos de endereço nascem de novo, e o que se acrescenta segue os outros.
final _relocations = Expando<int>();

/// O CLINT e o PLIC: blocos sem `kind`, ligados nas interrupções do núcleo.
bool _isInterruptBlock(String key, Map<dynamic, dynamic> block) =>
    block['kind'] == null && (key == 'CLINT' || key == 'PLIC');

/// O limite de pinos de um grupo no hardware.
const _maxGroupPins = 32;

class PeripheralsForm extends StatelessWidget {
  const PeripheralsForm({
    super.key,
    required this.pending,
    required this.onChanged,
    required this.offers,
    required this.kinds,
    this.board,
    this.pins = const [],
    this.resolved = const {},
    this.revision = 0,
    this.details,
    this.onRenameRefused,
    this.pinChoice = false,
  });

  /// Se o Tools aceita escolher os pinos de um periférico.
  final bool pinChoice;

  final PendingDocument pending;
  final VoidCallback onChanged;
  final List<Offer> offers;
  final List<PeripheralKindInfo> kinds;
  final BoardInfo? board;
  final List<PinInfo> pins;

  /// O endereço e o tamanho que o arquivo salvo resolveu, por nome.
  final Map<String, Region> resolved;

  /// Muda quando o documento é alterado fora do formulário, para os campos
  /// nascerem de novo.
  final int revision;

  /// O que mais um cartão mostra, abaixo dos campos do formulário.
  final Widget Function(String key)? details;

  /// Chamado quando o nome novo está vazio ou já existe.
  final void Function(String key, String to)? onRenameRefused;

  Map<dynamic, dynamic> get _peripherals {
    final map = pending.current['peripherals'];
    return map is Map ? map : const {};
  }

  void _set(List<Object> path, Object? value) {
    pending.set(path, value);
    onChanged();
  }

  /// Os sinais da placa de um bloco: os da oferta do mesmo tipo e papel.
  List<String> _signals(String key, Map<dynamic, dynamic> block) {
    for (final offer in offers) {
      if (offer.key == key) return offer.signals;
    }
    for (final offer in offers) {
      if (offer.kind == block['kind'] && offer.block['role'] == block['role']) {
        return offer.signals;
      }
    }
    return const [];
  }

  /// `LEDR[9:0]` vale para os pinos `LEDR[0]` a `LEDR[9]`.
  List<PinInfo> _pinsOf(List<String> signals) {
    final names = {for (final s in signals) s.split('[').first};
    return [
      for (final pin in pins)
        if (names.contains(pin.name.split('[').first)) pin,
    ];
  }

  /// Quantos pinos (ou dígitos) há para agrupar.
  int _count(Map<dynamic, dynamic> block) {
    final role = block['kind'] == 'seg_display' ? 'display' : block['role'];
    final io = board?.io[role];
    return io is Map && io['count'] is int ? io['count'] as int : 0;
  }

  Widget _groups(String key, Map<dynamic, dynamic> block) {
    final count = _count(block);
    final groups = block['groups'];
    final mode = groups == 'all' || groups == null
        ? 'all'
        : groups == 'solo'
        ? 'solo'
        : 'custom';
    final path = <Object>['peripherals', key, 'groups'];
    final list = [
      if (groups is List)
        for (final g in groups) [...(g as List).cast<int>()],
    ];
    final used = {for (final g in list) ...g};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 12, bottom: 6),
          child: Text('Pinos ligados e seus registradores'),
        ),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'all', label: Text('Todos juntos')),
            ButtonSegment(value: 'solo', label: Text('Um por pino')),
            ButtonSegment(value: 'custom', label: Text('Personalizado')),
          ],
          selected: {mode},
          onSelectionChanged: (s) => _set(
            path,
            s.first == 'custom'
                ? [
                    [for (var i = 0; i < count && i < 8; i++) i],
                  ]
                : s.first,
          ),
        ),
        if (mode == 'custom') ...[
          for (var g = 0; g < list.length; g++)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('Grupo ${g + 1}'),
                      if (list.length > 1)
                        IconButton(
                          tooltip: 'Remover grupo',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => _set(path, [...list]..removeAt(g)),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var i = 0; i < count; i++)
                        FilterChip(
                          label: Text('$i'),
                          selected: list[g].contains(i),
                          // Um pino só pode estar em um grupo.
                          onSelected: !list[g].contains(i) && used.contains(i)
                              ? null
                              : (on) => _set(path, [
                                  for (var j = 0; j < list.length; j++)
                                    j != g
                                        ? list[j]
                                        : on
                                        ? ([...list[j], i]..sort())
                                        : [
                                            for (final x in list[j])
                                              if (x != i) x,
                                          ],
                                ]),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          TextButton.icon(
            onPressed: () => _set(path, [...list, <int>[]]),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Adicionar grupo'),
          ),
        ],
      ],
    );
  }

  Widget _kindField(String key, Map<dynamic, dynamic> block, KindField field) {
    final path = <Object>['peripherals', key, field.name];
    final value = block[field.name];
    if (field.type == 'bool') {
      return FilterChip(
        key: ValueKey('field-$key-${field.name}'),
        label: Text(fieldLabel(field.name)),
        selected: value == true,
        onSelected: (on) {
          // Sem o campo, os sinais que ele liga deixam de ocupar pinos.
          final chosen = block['pins'];
          final kind = kinds.where((k) => k.kind == block['kind']).firstOrNull;
          if (!on && chosen is Map && kind != null) {
            final valid = {
              for (final p in kind.pinsOf({...block, field.name: false}))
                p.name,
            };
            _setPins(key, {
              for (final e in chosen.entries)
                if (valid.contains(e.key)) '${e.key}': e.value,
            });
          }
          _set(path, on);
        },
      );
    }
    if (field.type == 'choice') {
      return SizedBox(
        width: 220,
        child: DropdownButtonFormField<String>(
          key: ValueKey('field-$key-${field.name}'),
          initialValue: field.choices.contains('$value') ? '$value' : null,
          decoration: InputDecoration(labelText: fieldLabel(field.name)),
          items: [
            for (final c in field.choices)
              DropdownMenuItem(value: c, child: Text(c)),
          ],
          onChanged: (v) => _set(path, v),
        ),
      );
    }
    return SizedBox(
      width: 220,
      child: TextFormField(
        key: ValueKey('field-$key-${field.name}'),
        initialValue: value == null ? '' : '$value',
        decoration: InputDecoration(
          labelText: fieldLabel(field.name),
          hintText: 'padrão',
          floatingLabelBehavior: FloatingLabelBehavior.always,
        ),
        onChanged: (text) {
          if (text.trim().isEmpty) {
            pending.delete(path);
            onChanged();
          } else {
            _set(path, parseFieldValue(text, field.type == 'int' ? null : ''));
          }
        },
      ),
    );
  }

  /// O modo da saída de vídeo, entre os da placa. Vai em `io.video` e quem
  /// diz se o PLL faz o relógio de pixel é o Tools.
  Widget _videoMode(List<String> modes, String defaultMode) {
    const path = <Object>['io', 'video'];
    final video = valueAt(pending.current, path);
    final current =
        video is Map && video['width'] != null && video['height'] != null
        ? '${video['width']}x${video['height']}@${video['refresh_hz'] ?? 60}'
        : '';
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: DropdownButtonFormField<String>(
        key: const ValueKey('video-mode'),
        initialValue: current,
        decoration: const InputDecoration(
          labelText: 'Modo de vídeo',
          helperText:
              'Há modos cujo relógio de pixel o PLL não faz com os relógios '
              'atuais; use Conferir.',
          helperMaxLines: 2,
        ),
        items: [
          DropdownMenuItem(
            value: '',
            child: Text('Padrão da placa ($defaultMode)'),
          ),
          for (final mode in {...modes, if (current.isNotEmpty) current})
            DropdownMenuItem(value: mode, child: Text(mode)),
        ],
        onChanged: (mode) => _setVideoMode(mode ?? ''),
      ),
    );
  }

  void _setVideoMode(String mode) {
    const path = <Object>['io', 'video'];
    const fields = ['width', 'height', 'refresh_hz'];
    pending.revert(path);
    final found = RegExp(r'^(\d+)x(\d+)@(\d+)$').firstMatch(mode);
    if (found == null) {
      for (final field in fields) {
        pending.delete([...path, field]);
      }
    } else {
      final values = {
        for (final (i, field) in fields.indexed)
          field: int.parse(found[i + 1]!),
      };
      if (valueAt(pending.current, path) == null) {
        // Escrever em `io` desliga o padrão do Tools, e sem o framebuffer
        // reduzido de um projeto novo ele não cabe na janela do periférico.
        pending.set(path, {
          'pixel_format': 'indexed',
          'fb_width': 320,
          'fb_height': 200,
          ...values,
        });
      } else {
        for (final e in values.entries) {
          pending.set([...path, e.key], e.value);
        }
      }
    }
    onChanged();
  }

  /// Escreve o `pins` inteiro de um periférico; sem escolhas, volta ao da
  /// placa.
  void _setPins(String key, Map<String, dynamic> chosen) {
    final path = <Object>['peripherals', key, 'pins'];
    pending.revert(path);
    if (chosen.isEmpty) {
      pending.delete(path);
    } else {
      pending.set(path, chosen);
    }
    onChanged();
  }

  /// As listas de pinos do cartão, se o Tools e o tipo as têm.
  Widget? _pinChoices(String key, Map<dynamic, dynamic> block) {
    final kind = kinds.where((k) => k.kind == block['kind']).firstOrNull;
    final board = this.board;
    if (!pinChoice || kind == null || board == null) return null;
    final signals = kind.pinsOf(block);
    if (signals.isEmpty) return null;
    final role = kind.roles.firstOrNull ?? kind.kind;
    // Sem o papel na placa, o periférico só funciona com os pinos escritos.
    final needed = !board.buses.containsKey(role);
    return ExpansionTile(
      key: PageStorageKey('pins-$key'),
      tilePadding: EdgeInsets.zero,
      initiallyExpanded: needed,
      maintainState: true,
      title: const Text('Pinos da placa por sinal'),
      childrenPadding: const EdgeInsets.only(bottom: 12),
      children: [
        PinChoices(
          id: key,
          kind: kind,
          block: block,
          board: board,
          pins: pins,
          taken: takenSignals(_peripherals, pins, except: key),
          onChanged: (chosen) => _setPins(key, chosen),
        ),
      ],
    );
  }

  void _remove(String key, Map<dynamic, dynamic> block) {
    // Sem o periférico, o `io.video` volta a ser assunto do Tools.
    if (block['kind'] == 'video') pending.revert(['io', 'video']);
    pending.delete(['peripherals', key]);
    onChanged();
  }

  Widget _card(BuildContext context, String key, Map<dynamic, dynamic> block) {
    final (title, icon, text) = _describe(key, block);
    final kind = kinds.where((k) => k.kind == block['kind']).firstOrNull;
    final signals = _signals(key, block);
    final real = _pinsOf(signals);
    final video = block['kind'] == 'video' ? board?.video : null;
    final modes = [for (final m in video?['modes'] as List? ?? const []) '$m'];
    final region = resolved[key];
    Widget fresh(String part, Widget child) =>
        KeyedSubtree(key: ValueKey('$part@$revision'), child: child);
    return Card(
      key: ValueKey('peripheral-$key'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      if (text.isNotEmpty)
                        Text(
                          text,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                if (region != null)
                  SelectableText(
                    '${region.base} · ${shortBytes(region.sizeBytes)}',
                    style: const TextStyle(fontFamily: 'monospace'),
                  ),
                IconButton(
                  tooltip: 'Remover $key',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _remove(key, block),
                ),
              ],
            ),
            const SizedBox(height: 10),
            fresh(
              'fields',
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      key: ValueKey('name-$key'),
                      initialValue: key,
                      decoration: const InputDecoration(
                        labelText: 'Nome',
                        helperText: 'Enter para renomear',
                      ),
                      onFieldSubmitted: (to) {
                        final name = to.trim();
                        if (name == key) return;
                        if (pending.rename(['peripherals', key], name)) {
                          onChanged();
                        } else {
                          onRenameRefused?.call(key, name);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AutoAddressField(
                      id: key,
                      initial: '${block['base'] ?? 'auto'}',
                      helper: 'auto deixa o Tools escolher',
                      onChanged: (v) {
                        if (v.isNotEmpty) {
                          _set(['peripherals', key, 'base'], v);
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
            if (modes.isNotEmpty)
              fresh('video', _videoMode(modes, '${video!['default_mode']}')),
            if (kind != null && kind.fields.isNotEmpty)
              fresh(
                'settings',
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Ajustes do periférico'),
                  childrenPadding: const EdgeInsets.only(top: 8, bottom: 8),
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final field in kind.fields)
                          _kindField(key, block, field),
                      ],
                    ),
                  ],
                ),
              ),
            if (const {'gpio', 'seg_display'}.contains(block['kind']) &&
                _count(block) > 0)
              _groups(key, block),
            if (_pinChoices(key, block) case final choices?)
              fresh('pins', choices),
            if (signals.isNotEmpty && block['pins'] == null)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  real.isEmpty
                      ? 'Sinais da placa: ${signals.join(', ')}'
                      : 'Pinos reais da placa (${real.length})',
                ),
                childrenPadding: const EdgeInsets.only(bottom: 8),
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final pin in real)
                        Chip(label: Text('${pin.name} → ${pin.pin}')),
                      if (real.isEmpty)
                        for (final s in signals) Chip(label: Text(s)),
                    ],
                  ),
                ],
              ),
            ?details?.call(key),
          ],
        ),
      ),
    );
  }

  /// Põe todos em sequência a partir de [base]; sem ela, o Tools escolhe o
  /// endereço de cada um.
  void _relocate(int? base) {
    if (base == null) {
      for (final e in _peripherals.entries) {
        if (e.value is Map) {
          pending.set(['peripherals', '${e.key}', 'base'], 'auto');
        }
      }
    } else {
      for (final e in packPeripherals(_peripherals, base, resolved).entries) {
        pending.set(['peripherals', e.key, 'base'], addressText(e.value));
      }
    }
    _relocations[pending] = (_relocations[pending] ?? 0) + 1;
    onChanged();
  }

  /// Acrescenta um bloco; depois de uma reorganização ele vai para depois dos
  /// outros, e não para o endereço padrão da oferta.
  void _add(String key, Map<String, dynamic> block) {
    _set(
      ['peripherals', key],
      _relocations[pending] == null
          ? block
          : {
              ...block,
              'base': addressText(
                nextFree(_peripherals, slotOf(block, null), resolved),
              ),
            },
    );
  }

  /// Os pinos (ou dígitos) que nenhum bloco do mesmo tipo e papel usa.
  /// Um atalho (`all`, `solo`...) usa todos.
  List<int> _freePins(Map<dynamic, dynamic> block) {
    final used = <int>{};
    for (final other in _peripherals.values) {
      if (other is! Map ||
          other['kind'] != block['kind'] ||
          other['role'] != block['role']) {
        continue;
      }
      final groups = other['groups'];
      if (groups is! List) return const [];
      for (final group in groups) {
        used.addAll((group as List).cast<int>());
      }
    }
    return [
      for (var i = 0; i < _count(block); i++)
        if (!used.contains(i)) i,
    ];
  }

  /// Uma oferta sai da lista quando já foi acrescentada, a não ser que ela
  /// seja de grupos e ainda haja pino livre para outro bloco.
  bool _canAdd(Offer offer) =>
      !_peripherals.containsKey(offer.key) ||
      offer.block.containsKey('groups') && _freePins(offer.block).isNotEmpty;

  /// Acrescenta uma oferta. Um bloco a mais do mesmo tipo e papel nasce com
  /// um grupo dos pinos livres, no próximo endereço livre.
  void _addOffer(Offer offer) {
    final another = _peripherals.values.any(
      (other) =>
          offer.block.containsKey('groups') &&
          other is Map &&
          other['kind'] == offer.block['kind'] &&
          other['role'] == offer.block['role'],
    );
    final key = _freeKey(offer.key);
    if (!another) return _add(key, offer.block);
    final block = <String, dynamic>{
      ...offer.block,
      'groups': [_freePins(offer.block).take(_maxGroupPins).toList()],
    };
    _set(
      ['peripherals', key],
      {
        ...block,
        'base': addressText(
          nextFree(_peripherals, slotOf(block, null), resolved),
        ),
      },
    );
  }

  String _freeKey(String key) {
    var name = key;
    for (var i = 2; _peripherals.containsKey(name); i++) {
      name = '${key}_$i';
    }
    return name;
  }

  Future<void> _byKind(BuildContext context) async {
    final added = await showDialog<NewPeripheral>(
      context: context,
      builder: (_) => PeripheralDialog(
        offers: const [],
        kinds: kinds,
        taken: {for (final k in _peripherals.keys) '$k'},
        board: board,
        pins: pins,
        peripherals: _peripherals,
        pinChoice: pinChoice,
      ),
    );
    if (added != null) _add(added.key, added.block);
  }

  /// Um grupo: o que dá para acrescentar e os cartões do que já existe.
  List<Widget> _group(
    BuildContext context, {
    required String title,
    required String about,
    required bool interrupts,
  }) {
    final theme = Theme.of(context);
    bool belongs(String key, Map<dynamic, dynamic> block) =>
        _isInterruptBlock(key, block) == interrupts;
    final available = [
      for (final offer in offers)
        if (_canAdd(offer) && belongs(offer.key, offer.block)) offer,
    ];
    final present = [
      for (final entry in _peripherals.entries)
        if (entry.value case final Map<dynamic, dynamic> block)
          if (belongs('${entry.key}', block))
            (key: '${entry.key}', block: block),
    ];
    return [
      Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Text(title, style: theme.textTheme.titleMedium),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Text(about, style: theme.textTheme.bodySmall),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final offer in available)
            ActionChip(
              key: ValueKey('add-offer-${offer.name}'),
              avatar: const Icon(Icons.add, size: 18),
              label: Text(
                '${_describe(offer.key, offer.block).$1} (${_freeKey(offer.key)})',
              ),
              onPressed: () => _addOffer(offer),
            ),
          if (!interrupts)
            ActionChip(
              key: const ValueKey('add-by-type'),
              avatar: const Icon(Icons.tune, size: 18),
              label: const Text('Outro, por tipo…'),
              onPressed: () => _byKind(context),
            ),
        ],
      ),
      const SizedBox(height: 12),
      CardGrid(
        key: ValueKey(('cards', interrupts, _relocations[pending])),
        children: [
          for (final item in present) _card(context, item.key, item.block),
        ],
      ),
      if (present.isEmpty) const Text('Nenhum.'),
    ];
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_peripherals.isNotEmpty) ...[
        const SizedBox(height: 12),
        _BaseAddress(
          key: ValueKey(('base', _relocations[pending])),
          initial: switch (lowestBase(_peripherals)) {
            final base? => addressText(base),
            null => 'auto',
          },
          onApply: _relocate,
        ),
      ],
      ..._group(
        context,
        title: 'Interrupções e tempo',
        about:
            'Ligados direto no núcleo: o CLINT dá o timer e a interrupção de '
            'software, o PLIC entrega as dos periféricos. Exigem Interrupts no '
            'Core, que o Tools ajusta junto.',
        interrupts: true,
      ),
      ..._group(
        context,
        title: 'Periféricos',
        about: 'O que fala com o mundo de fora, no que esta placa oferece.',
        interrupts: false,
      ),
    ],
  );
}

/// O endereço base dos periféricos e o botão que os reorganiza a partir dele.
class _BaseAddress extends StatefulWidget {
  const _BaseAddress({super.key, required this.initial, required this.onApply});

  final String initial;

  /// Sem endereço (`auto`), o Tools escolhe o de cada periférico.
  final void Function(int? base) onApply;

  @override
  State<_BaseAddress> createState() => _BaseAddressState();
}

class _BaseAddressState extends State<_BaseAddress> {
  late final _text = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _apply() {
    final text = _text.text.trim();
    final auto = text.toLowerCase() == 'auto';
    final base = auto ? null : parseBytes(text);
    if (!auto && (base == null || base < 0 || base > 0xFFFFFFFF)) {
      setState(() => _error = 'Use um endereço como 0x80000000, ou auto.');
      return;
    }
    setState(() => _error = null);
    widget.onApply(base);
  }

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: TextField(
          key: const ValueKey('peripheral-base'),
          controller: _text,
          decoration: InputDecoration(
            labelText: 'Endereço base dos periféricos',
            helperText:
                'Reorganizar põe todos em sequência a partir dele; cada cartão '
                'continua editável, e Conferir acusa sobreposição. Com auto, '
                'o Tools escolhe todos.',
            helperMaxLines: 3,
            errorText: _error,
          ),
          onSubmitted: (_) => _apply(),
        ),
      ),
      const SizedBox(width: 8),
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: OutlinedButton.icon(
          key: const ValueKey('relocate'),
          onPressed: _apply,
          icon: const Icon(Icons.low_priority),
          label: const Text('Reorganizar'),
        ),
      ),
    ],
  );
}
