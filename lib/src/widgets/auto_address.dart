/// Um campo de endereço inicial: um número ou `auto`, que o lápis escreve.
library;

import 'package:material_ui/material_ui.dart';

import 'magic_pencil.dart';

/// O campo guarda o próprio texto, para o lápis poder trocá-lo.
class AutoAddressField extends StatefulWidget {
  const AutoAddressField({
    super.key,
    required this.id,
    required this.initial,
    required this.onChanged,
    this.label = 'Endereço inicial',
    this.helper,
    this.readOnly = false,
  });

  /// Nomeia o campo (`base-<id>`) e o botão (`auto-<id>`).
  final String id;
  final String initial;

  /// O texto sem espaços, com `auto` sempre em minúsculas.
  final void Function(String base) onChanged;
  final String label;
  final String? helper;

  /// Sem digitar: só o lápis muda o campo.
  final bool readOnly;

  @override
  State<AutoAddressField> createState() => _AutoAddressFieldState();
}

class _AutoAddressFieldState extends State<AutoAddressField> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void didUpdateWidget(AutoAddressField old) {
    super.didUpdateWidget(old);
    if (widget.initial != old.initial && widget.initial != _text.text.trim()) {
      _text.text = widget.initial;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _change(String text) {
    final value = text.trim();
    widget.onChanged(value.toLowerCase() == 'auto' ? 'auto' : value);
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: ValueKey('base-${widget.id}'),
    controller: _text,
    readOnly: widget.readOnly,
    decoration: InputDecoration(
      labelText: widget.label,
      helperText: widget.helper,
      helperMaxLines: 3,
      suffixIcon: IconButton(
        key: ValueKey('auto-${widget.id}'),
        icon: const MagicPencilIcon(),
        tooltip: 'Escrever auto: o Tools escolhe o endereço',
        onPressed: () {
          _text.text = 'auto';
          _change('auto');
        },
      ),
    ),
    onChanged: _change,
  );
}
