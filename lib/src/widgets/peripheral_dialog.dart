/// Escolha de um periférico a acrescentar: uma das ofertas da placa (o bloco
/// vai como o `describe` deu) ou um `kind`, com o endereço `auto` e, quando o
/// Tools aceita, os pinos de cada sinal.
library;

import 'package:material_ui/material_ui.dart';

import '../tools/changes.dart';
import '../tools/models.dart';
import 'peripheral_labels.dart';
import 'pin_choices.dart';

/// A chave e o bloco escolhidos.
typedef NewPeripheral = ({String key, Map<String, dynamic> block});

class PeripheralDialog extends StatefulWidget {
  const PeripheralDialog({
    super.key,
    required this.offers,
    required this.kinds,
    required this.taken,
    this.board,
    this.pins = const [],
    this.peripherals = const {},
    this.pinChoice = false,
  });

  /// Sem ofertas, o diálogo é só o por tipo.
  final List<Offer> offers;
  final List<PeripheralKindInfo> kinds;

  /// As chaves que o documento já tem.
  final Set<String> taken;
  final BoardInfo? board;
  final List<PinInfo> pins;

  /// Os periféricos do documento, que já ocupam pinos.
  final Map<dynamic, dynamic> peripherals;

  /// Se o Tools aceita o `pins`.
  final bool pinChoice;

  @override
  State<PeripheralDialog> createState() => _PeripheralDialogState();
}

class _PeripheralDialogState extends State<PeripheralDialog> {
  final _key = TextEditingController();

  /// O último nome sugerido: o que a pessoa escreveu não é trocado.
  String _suggested = '';
  PeripheralKindInfo? _kind;
  String? _role;
  final Map<String, String> _values = {};
  Map<String, dynamic> _pins = {};
  String _error = '';

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  /// O que o Tools exige de um bloco novo além do endereço, e o `describe`
  /// não informa.
  static const _required = {
    'gpio': {'groups': 'all'},
    'seg_display': {'groups': 'all'},
    'timer': {'size': 32},
  };

  Map<String, dynamic> get _block => {
    'kind': _kind!.kind,
    // Um tipo de um papel só não aceita `role`: quem escolhe é quem tem mais.
    if (_kind!.roles.length > 1) 'role': ?_role,
    'base': 'auto',
    ...?_required[_kind!.kind],
    for (final e in _values.entries)
      if (e.value.trim().isNotEmpty)
        e.key: parseFieldValue(e.value, _textual(_kind!, e.key) ? '' : null),
  };

  void _addByKind() {
    final key = _key.text.trim();
    if (_kind == null || key.isEmpty) {
      setState(() => _error = 'Escolha o tipo e dê um nome.');
      return;
    }
    if (widget.taken.contains(key)) {
      setState(() => _error = 'Já existe um periférico $key.');
      return;
    }
    // Só vão os sinais que ainda valem com os campos escolhidos.
    final valid = {for (final p in _kind!.pinsOf(_block)) p.name};
    final pins = {
      for (final e in _pins.entries)
        if (valid.contains(e.key)) e.key: e.value,
    };
    Navigator.pop<NewPeripheral>(context, (
      key: key,
      block: {..._block, if (pins.isNotEmpty) 'pins': pins},
    ));
  }

  static bool _textual(PeripheralKindInfo kind, String name) => kind.fields.any(
    (f) => f.name == name && const {'choice', 'hex', 'addr7'}.contains(f.type),
  );

  void _setKind(PeripheralKindInfo? kind) => setState(() {
    _kind = kind;
    _role = (kind?.roles.length ?? 0) == 1 ? kind!.roles.single : null;
    _values.clear();
    _pins = {};
    _error = '';
    if (kind != null && _key.text == _suggested) {
      _suggested = suggestedName(kind.kind, widget.taken);
      _key.text = _suggested;
    }
  });

  Widget _field(KindField field) {
    final label = fieldLabel(field.name);
    final key = ValueKey('kind-field-${_kind!.kind}-${field.name}');
    final help = field.only.isEmpty ? null : 'só em ${field.only.join(', ')}';
    if (field.type == 'choice' || field.type == 'bool') {
      final choices = field.type == 'bool'
          ? const {'true': 'Sim', 'false': 'Não'}
          : {for (final c in field.choices) c: c};
      return DropdownButtonFormField<String>(
        key: key,
        decoration: InputDecoration(
          labelText: label,
          helperText: help,
          hintText: 'padrão',
          floatingLabelBehavior: FloatingLabelBehavior.always,
        ),
        items: [
          for (final e in choices.entries)
            DropdownMenuItem(value: e.key, child: Text(e.value)),
        ],
        onChanged: (v) => setState(() => _values[field.name] = v ?? ''),
      );
    }
    return TextFormField(
      key: key,
      decoration: InputDecoration(
        labelText: label,
        helperText: help,
        hintText: 'padrão',
        floatingLabelBehavior: FloatingLabelBehavior.always,
      ),
      // A largura de alguns sinais vem de um campo (`cs_count`, `lanes`).
      onChanged: (v) => setState(() => _values[field.name] = v),
    );
  }

  List<Widget> _offers() {
    final offers = [
      for (final o in widget.offers)
        if (!widget.taken.contains(o.key)) o,
    ];
    if (offers.isEmpty) return const [];
    return [
      const Text('O que a placa oferece'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final offer in offers)
            ActionChip(
              key: ValueKey('add-offer-${offer.name}'),
              label: Text(offer.key),
              onPressed: () => Navigator.pop<NewPeripheral>(context, (
                key: offer.key,
                block: offer.block,
              )),
            ),
        ],
      ),
      const Divider(height: 32),
      const Text('Ou por tipo, com o endereço escolhido pelo Tools'),
    ];
  }

  Widget? _pinSection() {
    final kind = _kind;
    final board = widget.board;
    if (!widget.pinChoice || kind == null || board == null) return null;
    if (kind.pinsOf(_block).isEmpty) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Pinos da placa'),
        const SizedBox(height: 8),
        PinChoices(
          id: 'new-${kind.kind}',
          kind: kind,
          block: {..._block, 'pins': _pins},
          board: board,
          pins: widget.pins,
          taken: takenSignals(widget.peripherals, widget.pins),
          onChanged: (pins) => setState(() => _pins = pins),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 16);
    return AlertDialog(
      title: const Text('Acrescentar periférico'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Padding(
            // O rótulo do primeiro campo sobe além da borda dele.
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                ..._offers(),
                gap,
                DropdownButtonFormField<PeripheralKindInfo>(
                  key: const ValueKey('peripheral-kind'),
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Tipo'),
                  items: [
                    for (final k in widget.kinds)
                      DropdownMenuItem(
                        value: k,
                        child: Text(kindLabel(k.kind)),
                      ),
                  ],
                  onChanged: _setKind,
                ),
                if ((_kind?.roles.length ?? 0) > 1) ...[
                  gap,
                  DropdownButtonFormField<String>(
                    key: ValueKey('peripheral-role-${_kind!.kind}'),
                    decoration: const InputDecoration(labelText: 'Ligado a'),
                    items: [
                      for (final r in _kind!.roles)
                        DropdownMenuItem(value: r, child: Text(kindLabel(r))),
                    ],
                    onChanged: (r) => _role = r,
                  ),
                ],
                gap,
                TextField(
                  key: const ValueKey('peripheral-name'),
                  controller: _key,
                  decoration: const InputDecoration(
                    labelText: 'Nome',
                    helperText: 'O nome no platform.yaml e no programa',
                  ),
                ),
                for (final field in _kind?.fields ?? const <KindField>[]) ...[
                  gap,
                  _field(field),
                ],
                if (_pinSection() case final section?) ...[gap, section],
                if (_error.isNotEmpty) ...[
                  gap,
                  Text(
                    _error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const ValueKey('add-by-kind'),
          onPressed: _addByKind,
          child: const Text('Acrescentar'),
        ),
      ],
    );
  }
}
