/// As alterações pendentes de um `platform.yaml`, no formato que o
/// `platform apply` recebe, e a prévia delas sobre o documento.
library;

import 'dart:convert';

/// Uma operação do `platform apply`.
class Change {
  const Change.set(this.path, this.value) : op = 'set', to = null;
  const Change.delete(this.path) : op = 'delete', value = null, to = null;
  const Change.rename(this.path, String this.to) : op = 'rename', value = null;

  /// Uma operação que o Tools devolveu pronta, como a opção de uma pendência.
  factory Change.fromJson(Map<String, dynamic> json) {
    final path = [for (final key in json['path'] as List) key as Object];
    return switch (json['op']) {
      'delete' => Change.delete(path),
      'rename' => Change.rename(path, '${json['to']}'),
      _ => Change.set(path, json['value']),
    };
  }

  final String op;

  /// Chaves de mapa (texto) e índices de lista (número).
  final List<Object> path;
  final Object? value;
  final String? to;

  Map<String, dynamic> toJson() => {
    'op': op,
    'path': path,
    if (op == 'set') 'value': value,
    if (op == 'rename') 'to': to,
  };
}

/// Cópia de um valor JSON.
Object? deepCopy(Object? value) => switch (value) {
  Map() => <String, dynamic>{
    for (final e in value.entries) '${e.key}': deepCopy(e.value),
  },
  List() => [for (final v in value) deepCopy(v)],
  _ => value,
};

bool sameValue(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);

/// O valor no caminho [path] de [document], ou null se não existe.
Object? valueAt(Object? document, List<Object> path) {
  var node = document;
  for (final key in path) {
    if (node is Map && key is String) {
      node = node[key];
    } else if (node is List && key is int && key >= 0 && key < node.length) {
      node = node[key];
    } else {
      return null;
    }
  }
  return node;
}

bool _exists(Object? document, List<Object> path) {
  if (path.isEmpty) return true;
  final parent = valueAt(document, path.sublist(0, path.length - 1));
  final key = path.last;
  if (parent is Map) return parent.containsKey(key);
  return parent is List && key is int && key >= 0 && key < parent.length;
}

void _apply(Map<String, dynamic> document, Change change) {
  Object node = document;
  for (var i = 0; i < change.path.length - 1; i++) {
    final key = change.path[i];
    if (node is Map<String, dynamic>) {
      var next = node['$key'];
      if (next == null && change.op == 'set') {
        next = node['$key'] = <String, dynamic>{};
      }
      node = next as Object;
    } else {
      final list = node as List;
      final index = key as int;
      if (index == list.length && change.op == 'set') {
        list.add(<String, dynamic>{});
      }
      node = list[index] as Object;
    }
  }
  final last = change.path.last;
  switch (change.op) {
    case 'set':
      if (node is List) {
        final index = last as int;
        if (index == node.length) {
          node.add(deepCopy(change.value));
        } else {
          node[index] = deepCopy(change.value);
        }
      } else {
        (node as Map<String, dynamic>)['$last'] = deepCopy(change.value);
      }
    case 'delete':
      if (node is List) {
        node.removeAt(last as int);
      } else {
        (node as Map<String, dynamic>).remove('$last');
      }
    case 'rename':
      final map = node as Map<String, dynamic>;
      final entries = map.entries.toList();
      map
        ..clear()
        ..addEntries([
          for (final e in entries)
            MapEntry(e.key == '$last' ? change.to! : e.key, e.value),
        ]);
  }
}

/// O documento salvo e as operações feitas sobre ele, em ordem.
class PendingDocument {
  PendingDocument(Map<String, dynamic> saved) : _saved = saved {
    _current = deepCopy(saved) as Map<String, dynamic>;
  }

  final Map<String, dynamic> _saved;
  late Map<String, dynamic> _current;
  final List<Change> _changes = [];

  /// O que a pessoa escolheu e o documento deixou de mostrar (a cache de um
  /// lado que trocou para um tipo que não a tem, os campos de um tipo que ela
  /// largou). Vive tanto quanto este documento: sobrevive a trocar de página e
  /// de aba, e some junto com as alterações quando elas são descartadas.
  final Map<String, Object?> remembered = {};

  /// Se o Tools deixa cada memória de dados ter a `base` própria
  /// (`limits.data_free_base`). Ligado, o app não apaga a `base` das memórias
  /// de dados depois da primeira ao reorganizar a lista.
  bool freeDataBase = false;

  /// O documento com as alterações pendentes.
  Map<String, dynamic> get current => _current;
  List<Change> get changes => List.unmodifiable(_changes);
  bool get dirty => _changes.isNotEmpty;

  /// O valor que o arquivo tem hoje em [path].
  Object? savedAt(List<Object> path) => valueAt(_saved, path);

  void set(List<Object> path, Object? value) {
    if (_exists(_current, path) && sameValue(valueAt(_current, path), value)) {
      return;
    }
    // Digitar num campo substitui a operação anterior dele.
    final last = _changes.lastOrNull;
    if (last != null && last.op == 'set' && sameValue(last.path, path)) {
      _changes.removeLast();
      _rebuild();
      // Voltar ao valor salvo não deixa alteração nenhuma.
      if (_exists(_current, path) &&
          sameValue(valueAt(_current, path), value)) {
        return;
      }
    }
    _add(Change.set(path, value));
  }

  /// Como o [set], mas vai ao Tools mesmo sem mudar o valor: o que o pedido
  /// escreve o Tools não deriva por cima.
  void force(List<Object> path, Object? value) => _add(Change.set(path, value));

  void delete(List<Object> path) {
    if (_exists(_current, path)) _add(Change.delete(path));
  }

  /// Põe [items] na lista de [path] a partir da posição [from], no lugar do que
  /// havia dali em diante. Só vai ao Tools o que difere do arquivo.
  void setTail(List<Object> path, int from, List<Object?> items) {
    _changes.removeWhere(
      (change) =>
          change.path.length > path.length &&
          sameValue(change.path.sublist(0, path.length), path) &&
          (change.path[path.length] as int) >= from,
    );
    _rebuild();
    for (var i = 0; i < items.length; i++) {
      set([...path, from + i], items[i]);
    }
    var length = (valueAt(_current, path) as List).length;
    while (length > from + items.length) {
      delete([...path, --length]);
    }
  }

  /// Esquece as operações pendentes em [prefix] e abaixo dele.
  void revert(List<Object> prefix) {
    _changes.removeWhere(
      (change) =>
          change.path.length >= prefix.length &&
          sameValue(change.path.sublist(0, prefix.length), prefix),
    );
    _rebuild();
  }

  /// Troca a chave de um mapa; devolve false se o nome novo já existe.
  bool rename(List<Object> path, String to) {
    final parent = valueAt(_current, path.sublist(0, path.length - 1));
    if (parent is! Map || !parent.containsKey(path.last)) return false;
    if (to.isEmpty || parent.containsKey(to)) return false;
    _add(Change.rename(path, to));
    return true;
  }

  void _add(Change change) {
    _changes.add(change);
    _apply(_current, change);
  }

  void _rebuild() {
    _current = deepCopy(_saved) as Map<String, dynamic>;
    for (final change in _changes) {
      _apply(_current, change);
    }
  }
}

/// Lê o texto de um campo. Listas e mapas são escritos em JSON; um campo que
/// já era texto continua texto; nos demais, números e booleanos são lidos.
Object? parseFieldValue(String text, Object? previous) {
  final trimmed = text.trim();
  if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
    try {
      return jsonDecode(trimmed);
    } on FormatException {
      return text;
    }
  }
  if (previous is String) return trimmed;
  // Um endereço é texto no contrato, mesmo começando agora.
  if (trimmed.startsWith('0x')) return trimmed;
  if (trimmed == 'true') return true;
  if (trimmed == 'false') return false;
  return int.tryParse(trimmed) ?? double.tryParse(trimmed) ?? trimmed;
}

/// O texto de um valor num campo.
String fieldText(Object? value) =>
    value is Map || value is List ? jsonEncode(value) : '${value ?? ''}';
