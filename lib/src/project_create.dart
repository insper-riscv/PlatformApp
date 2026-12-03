/// Criação de um projeto: o `new-project` trabalha numa pasta provisória que o
/// app cria dentro da pasta de projetos, e o projeto pronto é movido para o
/// lugar. Cancelamento e falha apagam só a pasta provisória.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'tools/api.dart';
import 'tools/envelope.dart';
import 'tools/runner.dart';

class CreatedProject {
  CreatedProject(this.folder, this.problems, {this.generationError});

  final String folder;
  final List<Problem> problems;

  /// O projeto ficou em disco, mas a geração falhou.
  final ToolsError? generationError;
}

/// Fechar o app cancela a criação e espera a pasta provisória sumir.
Future<CreatedProject> createProject(
  ToolsApi api,
  Map<String, dynamic> spec,
  String projects, {
  Operation? operation,
}) {
  final tracked = operation ?? Operation(cancel: CancelToken());
  return api.runner.work.track(
    tracked.cancel,
    () => _create(api, spec, projects, tracked),
  );
}

Future<CreatedProject> _create(
  ToolsApi api,
  Map<String, dynamic> spec,
  String projects,
  Operation operation,
) async {
  Directory(projects).createSync(recursive: true);
  final staging = Directory(projects).createTempSync('.criando-');
  try {
    Map<String, dynamic> data;
    var problems = const <Problem>[];
    ToolsError? generation;
    try {
      final answer = await api.newProject(
        spec,
        staging.path,
        operation: operation,
      );
      data = answer.value.json;
      problems = answer.problems;
    } on ToolsError catch (e) {
      // O contrato diz que a pasta fica quando só a geração falhou.
      if (e.code != 'generation_failed' || e.data?['project'] == null) rethrow;
      data = e.data!;
      problems = e.problems;
      generation = e;
    }
    final made = '${data['project']}';
    if (!p.isWithin(staging.path, made) || !Directory(made).existsSync()) {
      throw ToolsError(
        'invalid_reply',
        'O Tools não devolveu a pasta do projeto criado.',
      );
    }
    final destination = p.join(projects, p.basename(made));
    if (FileSystemEntity.typeSync(destination) !=
        FileSystemEntityType.notFound) {
      throw ToolsError(
        'exists',
        'Já existe $destination. Nada foi alterado; escolha outro nome.',
      );
    }
    Directory(made).renameSync(destination);
    return CreatedProject(destination, problems, generationError: generation);
  } finally {
    if (staging.existsSync()) staging.deleteSync(recursive: true);
  }
}
