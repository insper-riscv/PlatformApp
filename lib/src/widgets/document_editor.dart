/// Editor genérico de um pedaço do `platform.yaml`: mostra os mapas, listas e
/// valores como estão no documento. O que vale ou não vale é o Tools que diz.
library;

import 'package:material_ui/material_ui.dart';

import '../tools/changes.dart';

class DocumentEditor extends StatelessWidget {
  const DocumentEditor({
    super.key,
    required this.pending,
    required this.path,
    required this.generation,
    required this.onChanged,
  });

  final PendingDocument pending;
  final List<Object> path;

  /// Muda quando o documento é relido, para os campos nascerem de novo.
  final int generation;

  /// Chamado depois de cada alteração em [pending].
  final VoidCallback onChanged;

  static bool _nested(Object? value) =>
      value is Map || value is List && value.any((v) => v is Map || v is List);

  Widget _child(Object key) {
    final childPath = [...path, key];
    final value = valueAt(pending.current, childPath);
    final label = key is int ? '[$key]' : '$key';
    if (!_nested(value)) {
      return _Field(
        key: ValueKey('field:${childPath.join('.')}@$generation'),
        pending: pending,
        path: childPath,
        label: label,
        onChanged: onChanged,
      );
    }
    return ExpansionTile(
      key: PageStorageKey('tile:${childPath.join('.')}@$generation'),
      title: Text(label),
      initiallyExpanded: true,
      childrenPadding: const EdgeInsets.only(left: 16),
      children: [
        DocumentEditor(
          pending: pending,
          path: childPath,
          generation: generation,
          onChanged: onChanged,
        ),
      ],
    );
  }

  Future<void> _addField(BuildContext context) async {
    final entry = await showDialog<(String, String)>(
      context: context,
      builder: (context) => const _NewFieldDialog(),
    );
    if (entry == null || entry.$1.isEmpty) return;
    pending.set([...path, entry.$1], parseFieldValue(entry.$2, null));
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final value = valueAt(pending.current, path);
    if (value is! Map && value is! List) return _child0();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (value is Map)
          for (final key in value.keys) _child('$key')
        else
          for (var i = 0; i < (value as List).length; i++) _child(i),
        if (value is Map)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: ValueKey('add-field:${path.join('.')}'),
              onPressed: () => _addField(context),
              icon: const Icon(Icons.add),
              label: const Text('Campo'),
            ),
          ),
      ],
    );
  }

  /// Um caminho que é um valor simples (`console`).
  Widget _child0() => _Field(
    key: ValueKey('field:${path.join('.')}@$generation'),
    pending: pending,
    path: path,
    label: '${path.last}',
    onChanged: onChanged,
  );
}

class _Field extends StatelessWidget {
  const _Field({
    super.key,
    required this.pending,
    required this.path,
    required this.label,
    required this.onChanged,
  });

  final PendingDocument pending;
  final List<Object> path;
  final String label;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final value = valueAt(pending.current, path);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: TextFormField(
              initialValue: fieldText(value),
              decoration: InputDecoration(labelText: label, isDense: true),
              onChanged: (text) {
                // O tipo é o do valor salvo, não o do que se está digitando.
                pending.set(path, parseFieldValue(text, pending.savedAt(path)));
                onChanged();
              },
            ),
          ),
          IconButton(
            tooltip: 'Tirar $label',
            icon: const Icon(Icons.delete_outline),
            onPressed: () {
              pending.delete(path);
              onChanged();
            },
          ),
        ],
      ),
    );
  }
}

class _NewFieldDialog extends StatefulWidget {
  const _NewFieldDialog();

  @override
  State<_NewFieldDialog> createState() => _NewFieldDialogState();
}

class _NewFieldDialogState extends State<_NewFieldDialog> {
  final _name = TextEditingController();
  final _value = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Novo campo'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const ValueKey('new-field-name'),
          controller: _name,
          decoration: const InputDecoration(labelText: 'Nome'),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('new-field-value'),
          controller: _value,
          decoration: const InputDecoration(
            labelText: 'Valor',
            helperText: 'Mapas e listas em JSON.',
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () =>
            Navigator.pop(context, (_name.text.trim(), _value.text)),
        child: const Text('Acrescentar'),
      ),
    ],
  );
}
