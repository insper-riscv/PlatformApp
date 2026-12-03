/// Edição do texto de um `platform.yaml` linha a linha, para que os
/// comentários e o layout do arquivo fiquem como estão.
library;

import 'package:yaml/yaml.dart';

/// Texto de um `platform.yaml` com as edições que o app faz.
class YamlText {
  YamlText(this.text);

  String text;

  /// Lê o texto como mapa. Devolve mapa vazio se não for um mapa.
  Map<String, dynamic> parse() {
    final dynamic doc = loadYaml(text);
    if (doc is! YamlMap) return <String, dynamic>{};
    return _plain(doc) as Map<String, dynamic>;
  }

  static dynamic _plain(dynamic node) {
    if (node is YamlMap) {
      return <String, dynamic>{
        for (final e in node.entries) '${e.key}': _plain(e.value),
      };
    }
    if (node is YamlList) return [for (final e in node) _plain(e)];
    return node;
  }

  /// Troca o valor de uma chave de primeiro nível escrita numa linha só
  /// (`profile: x`). Mantém o comentário no fim da linha.
  void setTopScalar(String key, String value) {
    final re = RegExp('^${RegExp.escape(key)}:[ \\t]*[^#\\n]*?([ \\t]+#.*)?\$',
        multiLine: true);
    if (!re.hasMatch(text)) {
      throw StateError('platform.yaml não tem a linha "$key:"');
    }
    text = text.replaceFirstMapped(
        re, (m) => '$key: $value${m.group(1) ?? ''}');
  }

  /// Como [setTopScalar], mas acrescenta a linha no fim do arquivo se a
  /// chave de primeiro nível ainda não existe.
  void setOrAppendTop(String key, String value) {
    final has = RegExp('^${RegExp.escape(key)}:', multiLine: true).hasMatch(text);
    if (has) {
      setTopScalar(key, value);
    } else {
      text = '${text.endsWith('\n') ? text : '$text\n'}$key: $value\n';
    }
  }

  /// Troca o valor de uma linha indentada `  chave: valor` (por exemplo
  /// `boot.entry`), mantendo o comentário no fim da linha.
  void setNestedScalar(String key, String value) {
    final re = RegExp(
        '^([ \\t]+${RegExp.escape(key)}:[ \\t]*)[^#\\n]*?([ \\t]+#.*)?\$',
        multiLine: true);
    if (!re.hasMatch(text)) {
      throw StateError('platform.yaml não tem a linha "  $key:"');
    }
    text = text.replaceFirstMapped(
        re, (m) => '${m.group(1)}$value${m.group(2) ?? ''}');
  }

  /// Troca `campo: valor` dentro de uma linha `  chave: {…}` de mapa em
  /// fluxo, por exemplo `memory.icache` e `size_bits`.
  void setFlowField(String parent, String field, String value) {
    final line = RegExp(
        '^([ \\t]+${RegExp.escape(parent)}:[ \\t]*\\{)([^}\\n]*)(\\}.*)\$',
        multiLine: true);
    final m = line.firstMatch(text);
    if (m == null) {
      throw StateError('platform.yaml não tem a linha "$parent: {…}"');
    }
    final body = m.group(2)!;
    final fieldRe = RegExp('(^|,\\s*)${RegExp.escape(field)}:\\s*[^,]*');
    final String newBody;
    if (fieldRe.hasMatch(body)) {
      newBody = body.replaceFirstMapped(
          fieldRe, (f) => '${f.group(1)}$field: $value');
    } else {
      newBody = '${body.trimRight()}, $field: $value';
    }
    text = text.replaceRange(m.start, m.end, '${m.group(1)}$newBody${m.group(3)}');
  }

  /// Troca o bloco de uma chave de primeiro nível (a linha `chave:` e as
  /// linhas indentadas ou de lista que a seguem) por [lines].
  void replaceBlock(String key, List<String> lines) {
    final all = text.split('\n');
    final start = all.indexWhere((l) => l.startsWith('$key:'));
    if (start < 0) {
      throw StateError('platform.yaml não tem o bloco "$key:"');
    }
    // O bloco vai até a última linha indentada ou de lista antes da próxima
    // chave: linhas em branco e comentários na coluna 0 no meio não o encerram,
    // e os que sobram antes da próxima chave ficam.
    var end = start + 1;
    for (var i = start + 1; i < all.length; i++) {
      final l = all[i];
      if (l.trim().isEmpty || l.startsWith('#')) continue;
      if (!(l.startsWith(' ') || l.startsWith('\t') || l.startsWith('- '))) break;
      end = i + 1;
    }
    all.replaceRange(start, end, ['$key:', ...lines]);
    text = all.join('\n');
  }
}

/// Chaves cujos inteiros o `platform.yaml` escreve em hexadecimal.
const _hexKeys = {'base', 'entry', 'wait_restart', 'offset', 'padding'};

String _scalarText(String key, Object? v) {
  if (v is int) {
    return _hexKeys.contains(key) ? '0x${v.toRadixString(16).toUpperCase().padLeft(8, '0')}' : '$v';
  }
  if (v == null) return 'null';
  return '$v';
}

/// Escreve [value] (mapa, lista ou valor simples) como linhas de YAML em
/// bloco, a partir de [indent] espaços, no estilo do `platform.yaml`:
/// mapas aninhados em bloco e inteiros de endereço em hexadecimal.
List<String> emitLines(Object? value, int indent) {
  final pad = ' ' * indent;
  final lines = <String>[];
  if (value is Map) {
    for (final e in value.entries) {
      final key = '${e.key}';
      final v = e.value;
      if (v is Map && v.isNotEmpty) {
        lines.add('$pad$key:');
        lines.addAll(emitLines(v, indent + 2));
      } else if (v is List && v.isNotEmpty) {
        lines.add('$pad$key:');
        lines.addAll(emitLines(v, indent + 2));
      } else if (v is List) {
        lines.add('$pad$key: []');
      } else if (v is Map) {
        lines.add('$pad$key: {}');
      } else {
        lines.add('$pad$key: ${_scalarText(key, v)}');
      }
    }
  } else if (value is List) {
    for (final item in value) {
      if (item is Map && item.isNotEmpty) {
        final inner = emitLines(item, indent + 2);
        lines.add('$pad- ${inner.first.trimLeft()}');
        lines.addAll(inner.skip(1));
      } else {
        lines.add('$pad- ${_scalarText('', item)}');
      }
    }
  }
  return lines;
}
