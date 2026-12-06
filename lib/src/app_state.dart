/// Estado do app que a tela inicial e as configurações compartilham:
/// preferências, tema, a cópia local da base e a imagem `dev_tools`.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'docker_image.dart';
import 'settings.dart';
import 'tools/api.dart';
import 'tools/envelope.dart';
import 'tools/models.dart';
import 'tools/runner.dart';

class AppState extends ChangeNotifier {
  AppState(this.settings, this.api, {this.themeMode = ThemeMode.system});

  final Settings settings;
  final ToolsApi api;
  ThemeMode themeMode;

  /// A cópia local da base; null enquanto não foi consultada.
  BaseStatus? base;

  /// O que o `describe` da base respondeu; null até responder.
  BaseDescription? description;
  List<Problem> describeProblems = const [];

  /// Há uma operação da base ou da imagem em andamento.
  bool busy = false;
  String message = '';

  /// Saída ao vivo da operação em andamento.
  final List<String> log = [];
  CancelToken? _cancel;

  bool get ready => description != null;
  ToolsRunner get runner => api.runner;

  static Future<AppState> load() async {
    Settings.migratePreferences();
    final settings = await Settings.load();
    final prefs = await SharedPreferences.getInstance();
    final mode = switch (prefs.getString('theme')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    final api = ToolsApi(
      ToolsRunner(),
      baseFolder: ToolsApi.defaultBaseFolder(),
      source: settings.baseSource,
    );
    return AppState(settings, api, themeMode: mode);
  }

  Future<void> setTheme(ThemeMode mode) async {
    themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('theme', mode.name);
  }

  Future<void> setProjects(String value) async {
    settings.projects = value.trim();
    await settings.save();
  }

  Future<void> setBaseSource(String value) async {
    settings.baseSource = value.trim();
    api.source = settings.baseSource;
    await settings.save();
  }

  void cancel() => _cancel?.cancel();

  void _line(String line) {
    log.add(line);
    if (log.length > 500) log.removeAt(0);
    notifyListeners();
  }

  /// Roda uma operação por vez, guardando a saída e a falha para mostrar.
  Future<bool> _run(
    String label,
    Future<void> Function(Operation) action,
  ) async {
    if (busy) return false;
    busy = true;
    message = '$label…';
    log.clear();
    final cancel = _cancel = CancelToken();
    notifyListeners();
    try {
      await action(Operation(cancel: cancel, onLog: _line));
      message = '';
      return true;
    } on ToolsError catch (e) {
      message = '$label: ${e.message}';
      return false;
    } on Exception catch (e) {
      message = '$label: $e';
      return false;
    } finally {
      busy = false;
      _cancel = null;
      notifyListeners();
    }
  }

  Future<void> _describe(Operation operation) async {
    final answer = await api.describe(operation: operation);
    description = answer.value;
    describeProblems = answer.problems;
  }

  /// Ao abrir o app: baixa a imagem se falta, a base se falta, e a descreve.
  Future<void> start() async {
    imageLocal = await ToolsImageInfo.local();
    // Uma imagem escolhida por fora é do usuário: o app não a baixa.
    if (imageLocal == null && toolsImage == officialToolsImage) {
      await updateImage();
    }
    await ensureBase();
    unawaited(checkUpdates());
  }

  Future<void> ensureBase() => _run('Preparando a base', (operation) async {
    base = await api.baseStatus(remote: false, operation: operation);
    if (!base!.present) {
      message = 'Baixando a base (primeira vez)…';
      notifyListeners();
      base = await api.baseFetch(operation: operation);
    }
    await _describe(operation);
  });

  /// Baixa a base de novo, trocando a cópia só no fim.
  Future<void> updateBase() => _run('Atualizando a base', (operation) async {
    final current = await api.baseStatus(remote: false, operation: operation);
    base = current.present
        ? await api.baseUpdate(operation: operation)
        : await api.baseFetch(operation: operation);
    await _describe(operation);
  });

  // ---- versões e atualizações ------------------------------------------

  /// Digest da imagem `dev_tools` no computador e no GHCR (null = desconhecido).
  String? imageLocal;
  String? imageRemote;
  String? imageCreated;

  bool checking = false;
  bool imageBusy = false;
  String imageMessage = '';

  /// Andamento do download da imagem: fração de 0 a 1 (nula enquanto não
  /// começou ou se o Docker não informa) e o texto "42% · 1,2 GB de 3,0 GB".
  double? imageProgress;
  String imageProgressText = '';

  bool get baseOutdated => base?.updateAvailable ?? false;

  /// A imagem baixada não é a que o GHCR publica hoje.
  bool get imageOutdated =>
      imageLocal != null && imageRemote != null && imageLocal != imageRemote;

  /// Consulta o computador e o GitHub: a base e o digest do `dev_tools`.
  Future<void> checkUpdates() async {
    if (checking) return;
    checking = true;
    notifyListeners();
    final results = await Future.wait([
      ToolsImageInfo.local(),
      ToolsImageInfo.remote(),
      ToolsImageInfo.created(),
    ]);
    imageLocal = results[0];
    imageRemote = results[1];
    imageCreated = results[2];
    if (imageLocal != null && !busy) {
      try {
        base = await api.baseStatus();
      } on ToolsError catch (e) {
        message = 'Consultando a base: ${e.message}';
      }
    }
    checking = false;
    notifyListeners();
  }

  /// Baixa o `dev_tools` publicado hoje.
  Future<void> updateImage() async {
    if (imageBusy) return;
    imageBusy = true;
    imageMessage = 'Baixando $toolsImage (pode levar alguns minutos)…';
    imageProgress = null;
    imageProgressText = '';
    notifyListeners();
    final r = await ToolsImageInfo.pull(
      onProgress: (progress) {
        imageProgress = progress.fraction;
        imageProgressText = progress.text;
        notifyListeners();
      },
    );
    imageProgress = null;
    imageProgressText = '';
    imageBusy = false;
    imageMessage = r.ok
        ? 'Imagem atualizada.'
        : 'Falhou (código ${r.code}).\n${r.out}${r.err}';
    imageLocal = await ToolsImageInfo.local();
    notifyListeners();
  }

  /// O endereço da base, para mostrar ao usuário.
  String get baseDescription =>
      base?.source ??
      (api.source.isEmpty ? 'insper-riscv/Platform' : p.normalize(api.source));
}
