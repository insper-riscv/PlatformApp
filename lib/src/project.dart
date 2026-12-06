/// Um projeto em disco: a pasta com o `project.yaml` e o espaço de trabalho.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// Como o espaço de trabalho está montado.
enum ProjectLayout {
  /// `hardware/` com a `Platform` e os módulos.
  platform,

  /// Um checkout do Insper-RISC-V, de projetos criados por versões antigas.
  legacy,
}

class Project {
  Project({
    required this.folder,
    required this.name,
    required this.board,
    required this.workspace,
    required this.platformFile,
    required this.layout,
  });

  final String folder;
  final String name;

  /// Vazio num projeto sem placa (simulação).
  final String board;
  final String workspace;
  final String platformFile;
  final ProjectLayout layout;

  bool get legacy => layout == ProjectLayout.legacy;

  /// O `platform.yaml` a partir do espaço de trabalho.
  String get platformRelative => p.relative(platformFile, from: workspace);

  /// Se a cópia do Memory que o projeto compila tem o decodificador de faixas,
  /// que as várias memórias de instrução pedem. O `platform apply` não confere.
  bool get hasRangeDecoder => File(
    p.join(workspace, 'Memory', 'src', 'cache', 'SoC', 'mem_range_decoder.vhd'),
  ).existsSync();

  /// Os chips de memória que o Tools conhece, na cópia da base do projeto.
  String get chipsFolder => p.join(workspace, 'Memory', 'chips');

  /// O `config.yaml` ao lado da plataforma, existindo ou não.
  String get configFile => p.join(p.dirname(platformFile), 'config.yaml');

  /// Abre a pasta de um projeto (tem `project.yaml`), ou a pasta que contém
  /// um único projeto. Lança [FormatException] com o motivo.
  static Project open(String folder) {
    final manifest = File(p.join(folder, 'project.yaml'));
    if (!manifest.existsSync()) {
      final inner = Directory(folder).existsSync()
          ? [
              for (final e in Directory(folder).listSync())
                if (e is Directory &&
                    !p.basename(e.path).startsWith('.') &&
                    File(p.join(e.path, 'project.yaml')).existsSync())
                  e.path,
            ]
          : <String>[];
      if (inner.length == 1) return open(inner.single);
      throw FormatException(
        inner.isEmpty
            ? 'Esta pasta não é um projeto: falta o project.yaml.'
            : 'Há mais de um projeto nesta pasta. Escolha a pasta de um deles.',
      );
    }
    final Object? doc;
    try {
      doc = loadYaml(manifest.readAsStringSync());
    } on YamlException catch (e) {
      throw FormatException('project.yaml inválido: ${e.message}');
    }
    if (doc is! YamlMap || doc['repo'] == null || doc['platform'] == null) {
      throw const FormatException(
        'project.yaml inválido: faltam repo e platform.',
      );
    }
    final workspace = p.normalize(p.join(folder, '${doc['repo']}'));
    final platform = p.normalize(
      p.join(workspace, '${doc['platform']}', 'platform.yaml'),
    );
    // O manifesto não pode apontar para fora da pasta do projeto.
    if (!p.isWithin(folder, workspace) || !p.isWithin(workspace, platform)) {
      throw const FormatException('project.yaml aponta para fora da pasta');
    }
    final ProjectLayout layout;
    if (Directory(p.join(workspace, 'Platform')).existsSync()) {
      layout = ProjectLayout.platform;
    } else if (Directory(p.join(workspace, 'boards')).existsSync()) {
      layout = ProjectLayout.legacy;
    } else {
      throw FormatException(
        'Não reconheço este projeto: em ${p.basename(workspace)}/ não há a pasta '
        'Platform (formato atual) nem a pasta boards (projetos antigos, com o '
        'Insper-RISC-V).',
      );
    }
    if (!File(platform).existsSync()) {
      throw FormatException(
        'Falta o arquivo ${p.relative(platform, from: folder)}.',
      );
    }
    return Project(
      folder: folder,
      name: '${doc['name'] ?? p.basename(folder)}',
      board: '${doc['board'] ?? ''}',
      workspace: workspace,
      platformFile: platform,
      layout: layout,
    );
  }
}
