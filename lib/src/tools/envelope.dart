/// O documento JSON que cada comando do Tools devolve (`schema_version` 1):
/// campos desconhecidos são ignorados e outra versão é recusada.
library;

import 'dart:convert';

import 'runner.dart';

/// Versão do contrato que este app entende.
const schemaVersion = 1;

/// A versão do Tools que trouxe os comandos JSON.
const minimumTools = '1.49.0';

/// A versão do Tools que trouxe o `asic generate|check`.
const minimumAsicTools = '1.51.0';

/// Um achado sobre a plataforma ou o pedido.
class Problem {
  const Problem(this.severity, this.code, this.message, [this.path]);

  factory Problem.fromJson(Map<String, dynamic> json) => Problem(
    '${json['severity'] ?? 'error'}',
    '${json['code'] ?? 'check'}',
    '${json['message'] ?? ''}',
    json['path'] is List ? List<Object?>.from(json['path'] as List) : null,
  );

  /// `error`, `warning` ou `note`.
  final String severity;
  final String code;
  final String message;
  final List<Object?>? path;

  bool get isError => severity == 'error';
}

/// A resposta de um comando que deu certo.
class Reply {
  Reply(this.data, this.problems, this.toolsVersion);

  final Map<String, dynamic> data;
  final List<Problem> problems;
  final String toolsVersion;
}

/// Uma operação que falhou. [code] é o `error.code` do contrato ou um do app:
/// `cancelled`, `timeout`, `docker`, `unsupported_tools`,
/// `unsupported_schema` e `invalid_reply`.
class ToolsError implements Exception {
  ToolsError(
    this.code,
    this.message, {
    this.problems = const [],
    this.data,
    this.log = '',
  });

  final String code;
  final String message;
  final List<Problem> problems;

  /// O que foi feito antes da falha (`generation_failed` do `new-project`).
  final Map<String, dynamic>? data;

  /// A saída de progresso do comando.
  final String log;

  @override
  String toString() => message;
}

/// Lê o resultado de um comando JSON. Lança [ToolsError] se ele falhou, se não
/// respondeu um documento ou se o documento é de outra versão do contrato.
Reply parseReply(RunResult result) {
  ToolsError fail(String code, String message) =>
      ToolsError(code, message, log: result.err);

  if (result.outcome == RunOutcome.cancelled) {
    throw fail('cancelled', 'Operação cancelada.');
  }
  if (result.outcome == RunOutcome.timedOut) {
    throw fail('timeout', 'A operação passou do tempo limite e foi encerrada.');
  }
  Object? document;
  try {
    document = jsonDecode(result.out);
  } on FormatException {
    document = null;
  }
  if (document is! Map<String, dynamic>) {
    final text = result.err.trim();
    if (result.code == 125 || result.code == 126 || result.code == 127) {
      throw fail(
        'docker',
        'O Docker não conseguiu rodar a imagem de ferramentas.\n$text',
      );
    }
    if (result.code == 2) {
      throw fail(
        'unsupported_tools',
        'O riscv-tools da imagem dev_tools não conhece este comando. '
            'Este app precisa do Tools $minimumTools ou mais novo: '
            'atualize a imagem em Configurações.\n$text',
      );
    }
    throw fail(
      'invalid_reply',
      'O Tools não respondeu um documento JSON (código ${result.code}).\n$text',
    );
  }
  final version = document['schema_version'];
  if (version != schemaVersion) {
    throw fail(
      'unsupported_schema',
      'O Tools respondeu no formato $version e este app só entende o '
          '$schemaVersion: use a versão do app que acompanha esse Tools.',
    );
  }
  final problems = [
    for (final p in (document['problems'] as List? ?? const []))
      if (p is Map<String, dynamic>) Problem.fromJson(p),
  ];
  final data = document['data'] is Map<String, dynamic>
      ? document['data'] as Map<String, dynamic>
      : null;
  if (document['ok'] != true) {
    final error = document['error'] is Map
        ? document['error'] as Map
        : const <dynamic, dynamic>{};
    throw ToolsError(
      '${error['code'] ?? 'invalid_reply'}',
      '${error['message'] ?? 'O comando falhou sem dizer por quê.'}',
      problems: problems,
      data: data,
      log: result.err,
    );
  }
  return Reply(
    data ?? const {},
    problems,
    '${document['tools_version'] ?? ''}',
  );
}
