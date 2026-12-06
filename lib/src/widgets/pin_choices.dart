/// Uma lista por sinal de um periférico externo, com os pinos da placa que o
/// `describe` diz servirem: os dos conectores e o próprio da função.
library;

import 'package:material_ui/material_ui.dart';

import '../tools/models.dart';

/// O que já ocupa um pino do dispositivo: os outros periféricos que escolheram
/// pinos e os grupos dos blocos GPIO dos conectores.
Set<String> takenSignals(
  Map<dynamic, dynamic> peripherals,
  List<PinInfo> pins, {
  String? except,
}) {
  final found = <String>{};
  for (final MapEntry(:key, :value) in peripherals.entries) {
    if (key == except || value is! Map) continue;
    if (value['pins'] case final Map<dynamic, dynamic> chosen) {
      for (final v in chosen.values) {
        found.addAll(_names(v));
      }
    }
    if (value['kind'] == 'gpio' && _onExpansion(value)) {
      final groups = value['groups'];
      // Os atalhos (`all`, `solo`...) usam todos os pinos do conector.
      final used = groups is List
          ? {for (final g in groups) ...(g as List)}
          : null;
      found.addAll([
        for (final p in pins)
          if (p.header == 'gpio' && (used?.contains(p.headerIndex) ?? true))
            p.name,
      ]);
    }
  }
  return found;
}

bool _onExpansion(Map<dynamic, dynamic> block) =>
    block['role'] == 'gpio' || '${block['roles']}' == '[gpio]';

final _bus = RegExp(r'^(\w+)\[(\d+):(\d+)\]$');

/// Os sinais de um valor do `pins`: um sinal, um grupo `X[3:0]` ou a lista.
List<String> _names(Object? value) {
  if (value is List) return [for (final v in value) ..._names(v)];
  if (value is! String) return const [];
  final group = _bus.firstMatch(value);
  if (group == null) return [value];
  final a = int.parse(group[2]!), b = int.parse(group[3]!);
  return [
    for (var i = a < b ? a : b; i <= (a < b ? b : a); i++) '${group[1]}[$i]',
  ];
}

const _short = {'in': 'I', 'out': 'O', 'inout': 'IO'};
const _long = {'in': 'entrada', 'out': 'saída', 'inout': 'entrada e saída'};

String _pinText(PinInfo pin) =>
    '${pin.name} · PIN_${pin.pin} · ${_short[pin.direction] ?? pin.direction}'
    '${pin.conflict ? ' · compartilhado' : ''}';

class PinChoices extends StatelessWidget {
  const PinChoices({
    super.key,
    required this.id,
    required this.kind,
    required this.block,
    required this.board,
    required this.pins,
    required this.taken,
    required this.onChanged,
  });

  /// Distingue os campos de um periférico dos de outro.
  final String id;
  final PeripheralKindInfo kind;
  final Map<dynamic, dynamic> block;
  final BoardInfo board;
  final List<PinInfo> pins;

  /// Os sinais que outros já ocupam.
  final Set<String> taken;

  /// O `pins` novo do bloco; vazio volta tudo ao padrão da placa.
  final ValueChanged<Map<String, dynamic>> onChanged;

  String get _role => kind.roles.firstOrNull ?? kind.kind;

  Map<String, dynamic> get _chosen => {
    if (block['pins'] case final Map<dynamic, dynamic> map)
      for (final e in map.entries) '${e.key}': e.value,
  };

  /// Quantos bits o sinal tem neste bloco.
  int _width(KindPin pin) {
    if (pin.width > 0) return pin.width;
    final written = _names(_chosen[pin.name]).length;
    final field = block[pin.name == 'd' ? 'lanes' : 'cs_count'];
    return field is int && field > 0 ? field : (written > 1 ? written : 1);
  }

  /// Os pinos que servem a um sinal: o da própria função e os dos conectores,
  /// na direção que o Tools aceita e livres.
  List<PinInfo> _options(KindPin signal, Set<String> mine) {
    final own = {
      for (final group in board.busSignals(_role, signal.name))
        ..._names(group),
    };
    final busy = {
      for (final p in pins)
        if (taken.contains(p.name) || mine.contains(p.name)) p.pin,
    };
    bool fits(PinInfo p) =>
        signal.accepts.contains(p.direction) && !busy.contains(p.pin);
    return [
      for (final p in pins)
        if (own.contains(p.name) && fits(p)) p,
      for (final p in pins)
        if (!own.contains(p.name) && p.free && fits(p)) p,
    ];
  }

  void _pick(KindPin signal, int bit, String name) {
    final next = _chosen;
    if (name.isEmpty) {
      next.remove(signal.name);
      onChanged(next);
      return;
    }
    final width = _width(signal);
    if (width == 1) {
      next[signal.name] = name;
      onChanged(next);
      return;
    }
    final bits = _names(next[signal.name]);
    final mine = {for (final v in next.values) ..._names(v), name};
    final free = [for (final p in _options(signal, mine)) p.name];
    // Os bits ainda sem pino seguem o escolhido, na ordem da lista.
    final after = [
      for (final p in pins.skipWhile((p) => p.name != name))
        if (free.contains(p.name)) p.name,
    ];
    final rest = [...after, ...free].iterator;
    final list = <String>[];
    for (var i = 0; i < width; i++) {
      if (i == bit) {
        list.add(name);
      } else if (i < bits.length && bits[i] != name) {
        list.add(bits[i]);
      } else {
        while (rest.moveNext()) {
          if (!list.contains(rest.current)) break;
        }
        list.add(rest.current);
      }
    }
    next[signal.name] = list;
    onChanged(next);
  }

  Widget _signal(KindPin signal, int bit) {
    final width = _width(signal);
    final written = _names(_chosen[signal.name]);
    final value = bit < written.length ? written[bit] : '';
    final mine = {for (final v in _chosen.values) ..._names(v)}..remove(value);
    final options = _options(signal, mine);
    final fromBoard = board.busSignals(_role, signal.name);
    final empty = fromBoard.isNotEmpty
        ? 'Padrão da placa (${fromBoard.join(' ou ')})'
        : signal.required
        ? 'Escolha um pino'
        : 'Não ligar';
    final label = width > 1 ? '${signal.name}[$bit]' : signal.name;
    return DropdownButtonFormField<String>(
      key: ValueKey('pin-$id-${signal.name}-$bit-$value'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText:
            '$label (${_long[signal.direction] ?? signal.direction}'
            '${signal.required ? '' : ', opcional'})',
        floatingLabelBehavior: FloatingLabelBehavior.always,
      ),
      items: [
        DropdownMenuItem(
          value: '',
          child: Text(empty, overflow: TextOverflow.ellipsis),
        ),
        for (final p in options)
          DropdownMenuItem(
            value: p.name,
            child: Text(_pinText(p), overflow: TextOverflow.ellipsis),
          ),
        // O que o arquivo já tem aparece mesmo fora da lista.
        if (value.isNotEmpty && !options.any((p) => p.name == value))
          DropdownMenuItem(
            value: value,
            child: Text(value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => _pick(signal, bit, v ?? ''),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final signals = kind.pinsOf(block);
    final levels = {
      for (final p in pins)
        if (p.free && p.ioStandard.isNotEmpty) p.ioStandard,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (levels.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                Icon(
                  Icons.warning_amber,
                  size: 18,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Os pinos dos conectores são ${levels.join(' e ')}: '
                    'não ligue sinais de 5 V.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        for (final signal in signals)
          for (var bit = 0; bit < _width(signal); bit++)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: _signal(signal, bit),
            ),
      ],
    );
  }
}
