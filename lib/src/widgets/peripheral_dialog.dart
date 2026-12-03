/// Escolha de um periférico a acrescentar: uma das ofertas da placa (o bloco
/// vai como o `describe` deu) ou um `kind`, com o endereço `auto`.
library;

import 'package:material_ui/material_ui.dart';

import '../tools/changes.dart';
import '../tools/models.dart';

/// A chave e o bloco escolhidos.
typedef NewPeripheral = ({String key, Map<String, dynamic> block});

class PeripheralDialog extends StatefulWidget {
  const PeripheralDialog({
    super.key,
    required this.offers,
    required this.kinds,
    required this.taken,
  });

  final List<Offer> offers;
  final List<PeripheralKindInfo> kinds;

  /// As chaves que o documento já tem.
  final Set<String> taken;

  @override
  State<PeripheralDialog> createState() => _PeripheralDialogState();
}

class _PeripheralDialogState extends State<PeripheralDialog> {
  final _key = TextEditingController();
  PeripheralKindInfo? _kind;
  String? _role;
  final Map<String, String> _values = {};
  String _error = '';

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  void _addByKind() {
    final key = _key.text.trim();
    final kind = _kind;
    if (kind == null || key.isEmpty) {
      setState(() => _error = 'Escolha o tipo e dê um nome.');
      return;
    }
    if (widget.taken.contains(key)) {
      setState(() => _error = 'Já existe um periférico $key.');
      return;
    }
    Navigator.pop<NewPeripheral>(context, (
      key: key,
      block: {
        'kind': kind.kind,
        'role': ?_role,
        'base': 'auto',
        for (final e in _values.entries)
          if (e.value.trim().isNotEmpty)
            e.key: parseFieldValue(e.value, _textual(kind, e.key) ? '' : null),
      },
    ));
  }

  static bool _textual(PeripheralKindInfo kind, String name) => kind.fields.any(
    (f) => f.name == name && const {'choice', 'hex', 'addr7'}.contains(f.type),
  );

  Widget _field(KindField field) {
    if (field.type == 'choice' || field.type == 'bool') {
      final choices = field.type == 'bool'
          ? const ['true', 'false']
          : field.choices;
      return DropdownButtonFormField<String>(
        key: ValueKey('kind-field-${_kind!.kind}-${field.name}'),
        decoration: InputDecoration(labelText: field.name),
        items: [
          for (final c in choices) DropdownMenuItem(value: c, child: Text(c)),
        ],
        onChanged: (v) => _values[field.name] = v ?? '',
      );
    }
    return TextFormField(
      key: ValueKey('kind-field-${_kind!.kind}-${field.name}'),
      decoration: InputDecoration(
        labelText: field.name,
        helperText: field.only.isEmpty
            ? null
            : 'só em ${field.only.join(', ')}',
      ),
      onChanged: (v) => _values[field.name] = v,
    );
  }

  @override
  Widget build(BuildContext context) {
    final offers = [
      for (final o in widget.offers)
        if (!widget.taken.contains(o.key)) o,
    ];
    return AlertDialog(
      title: const Text('Acrescentar periférico'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('O que a placa oferece'),
              const SizedBox(height: 8),
              if (offers.isEmpty)
                const Text('Nada além do que o projeto já tem.'),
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
              DropdownButtonFormField<PeripheralKindInfo>(
                key: const ValueKey('peripheral-kind'),
                decoration: const InputDecoration(labelText: 'Tipo'),
                items: [
                  for (final k in widget.kinds)
                    DropdownMenuItem(value: k, child: Text(k.kind)),
                ],
                onChanged: (k) => setState(() {
                  _kind = k;
                  _role = (k?.roles.length ?? 0) == 1 ? k!.roles.single : null;
                  _values.clear();
                }),
              ),
              if ((_kind?.roles.length ?? 0) > 1)
                DropdownButtonFormField<String>(
                  key: ValueKey('peripheral-role-${_kind!.kind}'),
                  decoration: const InputDecoration(labelText: 'Papel'),
                  items: [
                    for (final r in _kind!.roles)
                      DropdownMenuItem(value: r, child: Text(r)),
                  ],
                  onChanged: (r) => _role = r,
                ),
              TextField(
                key: const ValueKey('peripheral-name'),
                controller: _key,
                decoration: const InputDecoration(
                  labelText: 'Nome (chave em peripherals)',
                ),
              ),
              for (final field in _kind?.fields ?? const <KindField>[])
                _field(field),
              if (_error.isNotEmpty)
                Text(
                  _error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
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
          child: const Text('Acrescentar por tipo'),
        ),
      ],
    );
  }
}
