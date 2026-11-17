import 'package:material_ui/material_ui.dart';

/// Coluna de uma tabela editável. Com [options] a célula é um dropdown;
/// com [boolean] é uma caixa de seleção.
class Col {
  const Col(this.key, this.label, {this.options, this.boolean = false, this.readOnly = false});

  final String key;
  final String label;
  final List<String>? options;
  final bool boolean;

  /// A célula mostra o valor e não deixa editar (a linha é fixa).
  final bool readOnly;
}

/// Tabela de linhas editáveis com adicionar, remover e aplicar.
/// Guarda o texto de cada célula; quem usa decide como escrevê-lo.
class TableEditor extends StatefulWidget {
  const TableEditor({
    super.key,
    required this.columns,
    required this.rows,
    required this.onApply,
    this.fixedRows = false,
  });

  final List<Col> columns;
  final List<Map<String, String>> rows;
  final void Function(List<Map<String, String>> rows) onApply;

  /// As linhas são fixas: sem botão de adicionar nem de remover.
  final bool fixedRows;

  @override
  State<TableEditor> createState() => _TableEditorState();
}

class _TableEditorState extends State<TableEditor> {
  late List<Map<String, String>> _rows;
  late List<Map<String, TextEditingController>> _ctrl;

  @override
  void initState() {
    super.initState();
    _rows = [for (final r in widget.rows) {...r}];
    _ctrl = [for (final r in _rows) _controllers(r)];
  }

  Map<String, TextEditingController> _controllers(Map<String, String> r) => {
        for (final c in widget.columns)
          if (c.options == null && !c.boolean)
            c.key: TextEditingController(text: r[c.key] ?? ''),
      };

  void _add() => setState(() {
        final r = {
          for (final c in widget.columns)
            c.key: c.options?.first ?? (c.boolean ? 'false' : '')
        };
        _rows.add(r);
        _ctrl.add(_controllers(r));
      });

  void _remove(int i) => setState(() {
        _rows.removeAt(i);
        _ctrl.removeAt(i);
      });

  void _apply() {
    for (var i = 0; i < _rows.length; i++) {
      _ctrl[i].forEach((k, c) => _rows[i][k] = c.text.trim());
    }
    widget.onApply([for (final r in _rows) {...r}]);
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < _rows.length; i++)
        Row(children: [
          for (final c in widget.columns)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _cell(c, i),
              ),
            ),
          if (!widget.fixedRows)
            IconButton(
              tooltip: 'Remover',
              onPressed: () => _remove(i),
              icon: const Icon(Icons.delete_outline)),
        ]),
      Row(children: [
        if (!widget.fixedRows)
          TextButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: const Text('Adicionar')),
        const Spacer(),
        FilledButton(onPressed: _apply, child: const Text('Aplicar')),
      ]),
    ]);
  }

  Widget _cell(Col c, int i) {
    if (c.options != null) {
      return DropdownButtonFormField<String>(
        initialValue: _rows[i][c.key],
        decoration: InputDecoration(labelText: c.label),
        items: [for (final o in c.options!) DropdownMenuItem(value: o, child: Text(o))],
        onChanged: (v) => _rows[i][c.key] = v ?? c.options!.first,
      );
    }
    if (c.boolean) {
      return CheckboxListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(c.label),
        value: _rows[i][c.key] == 'true',
        onChanged: (v) => setState(() => _rows[i][c.key] = '${v ?? false}'),
      );
    }
    return TextField(
      controller: _ctrl[i][c.key],
      enabled: !c.readOnly,
      decoration: InputDecoration(labelText: c.label),
    );
  }
}
