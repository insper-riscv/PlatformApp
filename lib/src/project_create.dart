/// Criação de um projeto: o `new-project` trabalha numa pasta provisória que o
/// app cria dentro da pasta de projetos, e o projeto pronto é movido para o
/// lugar. Cancelamento, falha e desistência apagam só a pasta provisória.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'project.dart';
import 'tools/api.dart';
import 'tools/changes.dart';
import 'tools/envelope.dart';
import 'tools/models.dart';

/// Um projeto em montagem: o Tools o cria numa pasta provisória, as páginas
/// editam o `platform.yaml` dele, e só ao terminar ele vai para o lugar.
class ProjectDraft {
  ProjectDraft._(this._staging, this.project, this.view, this.problems)
    : pending = PendingDocument(view.document);

  final Directory _staging;
  final Project project;
  final PlatformView view;
  final List<Problem> problems;
  final PendingDocument pending;

  /// Cria o rascunho com os padrões da base; o [spec] só diz nome, alvo e
  /// placa.
  static Future<ProjectDraft> start(
    ToolsApi api,
    Map<String, dynamic> spec,
    String projects, {
    required Operation operation,
  }) => api.runner.work.track(operation.cancel, () async {
    Directory(projects).createSync(recursive: true);
    final staging = Directory(projects).createTempSync('.criando-');
    try {
      final answer = await api.newProject(
        // O `platform apply` só aceita um projeto já gerado.
        {...spec, 'generate': true},
        staging.path,
        operation: operation,
      );
      final made = '${answer.value.json['project']}';
      if (!p.isWithin(staging.path, made) || !Directory(made).existsSync()) {
        throw ToolsError(
          'invalid_reply',
          'O Tools não devolveu a pasta do projeto criado.',
        );
      }
      final project = Project.open(made);
      final shown = await api.show(project, operation: operation);
      return ProjectDraft._(staging, project, shown.value, answer.problems);
    } catch (_) {
      if (staging.existsSync()) staging.deleteSync(recursive: true);
      rethrow;
    }
  });

  /// Apaga só a pasta provisória.
  void discard() {
    if (_staging.existsSync()) _staging.deleteSync(recursive: true);
  }

  /// Grava as escolhas, gera de novo e move o projeto para [projects]. Um
  /// erro nas escolhas deixa o rascunho como estava.
  Future<CreatedProject> finish(
    ToolsApi api,
    String projects, {
    required Operation operation,
  }) => api.runner.work.track(operation.cancel, () async {
    final destination = p.join(projects, p.basename(project.folder));
    if (FileSystemEntity.typeSync(destination) !=
        FileSystemEntityType.notFound) {
      throw ToolsError(
        'exists',
        'Já existe $destination. Nada foi alterado; escolha outro nome.',
      );
    }
    var found = problems;
    ToolsError? generation;
    if (pending.dirty) {
      try {
        final applied = await api.apply(
          project,
          pending.changes,
          revision: view.revision,
          generate: true,
          operation: operation,
        );
        found = [...found, ...applied.problems];
      } on ToolsError catch (e) {
        // As escolhas já foram gravadas: o projeto fica, sem o hardware.
        if (e.code != 'generation_failed') rethrow;
        found = [...found, ...e.problems];
        generation = e;
      }
    }
    Directory(project.folder).renameSync(destination);
    discard();
    return CreatedProject(destination, found, generationError: generation);
  });
}

class CreatedProject {
  CreatedProject(this.folder, this.problems, {this.generationError});

  final String folder;
  final List<Problem> problems;

  /// O projeto ficou em disco, mas a geração falhou.
  final ToolsError? generationError;
}
