/// O cache local do Insper-RISC-V: um clone da `main` em
/// `~/.insper-cache` (HTTPS, sem credencial), de onde o app lê as placas e os perfis e de onde
/// copia o checkout de cada projeto novo.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'tools.dart';

/// Repositório da `main` que o cache espelha.
const sourceUrl = 'https://github.com/insper-riscv/Insper-RISC-V.git';

/// O repositório é público: o git nunca deve parar pedindo credencial.
const _noPrompt = {'GIT_TERMINAL_PROMPT': '0'};

class InsperCache {
  InsperCache._(this.root);

  /// `~/.insper-cache`.
  final String root;

  static InsperCache forHome() {
    final home = Platform.environment['HOME'] ?? '';
    return InsperCache._(p.join(home, '.insper-cache'));
  }

  /// O clone da `main`.
  String get repo => p.join(root, 'Insper-RISC-V');

  bool get downloaded => Directory(p.join(repo, '.git')).existsSync();

  /// Catálogo de placas e perfis do clone, vazio se ainda não foi baixado.
  Catalog catalog() => Catalog.read(repo);

  /// Último commit do cache, como "abc1234 · 2026-11-13".
  Future<String> version() async {
    final r = await Process.run(
        'git', ['-C', repo, 'log', '-1', '--format=%h · %cs']);
    return r.exitCode == 0 ? '${r.stdout}'.trim() : 'desconhecida';
  }


  /// Commit completo do cache (HEAD), ou null se não há cache.
  Future<String?> localCommit() async {
    final r = await Process.run('git', ['-C', repo, 'rev-parse', 'HEAD']);
    return r.exitCode == 0 ? '${r.stdout}'.trim() : null;
  }

  /// Commit que a `main` tem hoje no GitHub, ou null se a consulta falhou.
  Future<String?> remoteCommit() async {
    try {
      final r = await Process.run('git', ['ls-remote', sourceUrl, 'main'],
          environment: _noPrompt).timeout(const Duration(seconds: 25));
      if (r.exitCode != 0) return null;
      final m = RegExp(r'^([0-9a-f]{40})\s', multiLine: true).firstMatch('${r.stdout}');
      return m?.group(1);
    } on Exception {
      return null;
    }
  }
  /// Baixa a `main` com os submódulos (clone raso). O git usa as
  /// credenciais do usuário, pois o repositório é privado.
  Future<RunResult> download() async {
    await Directory(root).create(recursive: true);
    final r = await Process.run('git', [
      'clone', '--depth', '1', '--branch', 'main',
      '--recurse-submodules', '--shallow-submodules',
      sourceUrl, repo,
    ], environment: _noPrompt);
    return RunResult(r.exitCode, '${r.stdout}', '${r.stderr}');
  }

  /// Traz a `main` mais recente para o cache, sem mexer em nada fora dele.
  Future<RunResult> update() async {
    final steps = <List<String>>[
      ['-C', repo, 'fetch', '--depth', '1', 'origin', 'main'],
      ['-C', repo, 'reset', '--hard', 'origin/main'],
      ['-C', repo, 'submodule', 'sync', '--recursive'],
      ['-C', repo, 'submodule', 'update', '--init', '--recursive', '--depth', '1', '--force'],
    ];
    final out = StringBuffer();
    for (final s in steps) {
      final r = await Process.run('git', s, environment: _noPrompt);
      out
        ..write(r.stdout)
        ..write(r.stderr);
      if (r.exitCode != 0) return RunResult(r.exitCode, '$out', '');
    }
    return RunResult(0, '$out', '');
  }

  /// Copia o cache para [target] (o checkout de um projeto novo), com o
  /// histórico do git, sem baixar nada de novo.
  Future<RunResult> copyTo(String target) async {
    if (Directory(target).existsSync()) {
      return RunResult(1, '', 'Já existe uma pasta em $target');
    }
    await Directory(p.dirname(target)).create(recursive: true);
    final r = await Process.run('cp', ['-a', repo, target]);
    return RunResult(r.exitCode, '${r.stdout}', '${r.stderr}');
  }
}
