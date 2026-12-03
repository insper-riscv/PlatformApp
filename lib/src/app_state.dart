import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cache.dart';
import 'docker_image.dart';
import 'profile_matrix.dart';
import 'tools.dart';

/// Estado do app que a tela inicial e as configurações compartilham:
/// preferências, tema e o cache da `main` do Insper-RISC-V.
class AppState extends ChangeNotifier {
  AppState._(this.settings, this.themeMode);

  final Settings settings;
  final InsperCache cache = InsperCache.forHome();

  ThemeMode themeMode;
  Catalog catalog = Catalog([], []);

  /// Matriz de perfis do núcleo (null até o Tools responder).
  ProfileMatrix? matrix;

  /// A última leitura da matriz falhou (Docker ausente ou imagem por baixar).
  bool matrixFailed = false;

  /// Último commit do cache ("abc1234 · 2026-11-13"), vazio sem cache.
  String version = '';

  /// Há um download ou uma atualização em andamento.
  bool busy = false;

  /// Resultado da última operação do cache, para mostrar ao usuário.
  String message = '';

  bool get cacheReady => cache.downloaded && catalog.boards.isNotEmpty;

  ToolsRunner get runner => const ToolsRunner();

  static Future<AppState> load() async {
    final settings = await Settings.load();
    final prefs = await SharedPreferences.getInstance();
    final mode = switch (prefs.getString('theme')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    final state = AppState._(settings, mode);
    await state._readCache();
    return state;
  }

  Future<void> _readCache() async {
    catalog = cache.catalog();
    version = cache.downloaded ? await cache.version() : '';
    notifyListeners();
    if (cacheReady) unawaited(_loadMatrix());
  }

  Future<void> _loadMatrix() async {
    matrixFailed = false;
    notifyListeners();
    try {
      matrix = await ProfileMatrix.load(cache.repo, runner);
    } on Exception {
      matrix = null;
    }
    matrixFailed = matrix == null;
    notifyListeners();
  }

  /// Tenta de novo a matriz que não pôde ser lida.
  Future<void> retryMatrix() async {
    if (cacheReady) await _loadMatrix();
  }

  /// Atualiza o que estiver desatualizado ou ausente: os dados da `main`
  /// e a imagem `dev_tools`.
  Future<void> updateAll() async {
    if (!cache.downloaded || cacheOutdated) await sync();
    if (imageLocal == null || imageOutdated) await updateImage();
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

  // ---- versões e atualizações ------------------------------------------

  /// Commit completo do cache e o da `main` no GitHub (null = desconhecido).
  String? cacheLocal;
  String? cacheRemote;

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

  /// O cache está atrás da `main`.
  bool get cacheOutdated =>
      cacheLocal != null && cacheRemote != null && cacheLocal != cacheRemote;

  /// A imagem baixada não é a que o GHCR publica hoje.
  bool get imageOutdated =>
      imageLocal != null && imageRemote != null && imageLocal != imageRemote;

  /// Consulta o computador e o GitHub: o commit da `main` e o digest do `dev_tools`.
  Future<void> checkUpdates() async {
    if (checking) return;
    checking = true;
    notifyListeners();
    final results = await Future.wait([
      cache.downloaded ? cache.localCommit() : Future<String?>.value(null),
      cache.remoteCommit(),
      ToolsImageInfo.local(),
      ToolsImageInfo.remote(),
      ToolsImageInfo.created(),
    ]);
    cacheLocal = results[0];
    cacheRemote = results[1];
    imageLocal = results[2];
    imageRemote = results[3];
    imageCreated = results[4];
    checking = false;
    notifyListeners();
  }

  /// Baixa o `dev_tools` publicado hoje.
  Future<void> updateImage() async {
    imageBusy = true;
    imageMessage = 'Baixando $toolsImage (pode levar alguns minutos)…';
    notifyListeners();
    imageProgress = null;
    imageProgressText = '';
    final r = await ToolsImageInfo.pull(onProgress: (p) {
      imageProgress = p.fraction;
      imageProgressText = p.text;
      notifyListeners();
    });
    imageProgress = null;
    imageProgressText = '';
    imageBusy = false;
    imageMessage = r.ok ? 'Imagem atualizada.' : 'Falhou (código ${r.code}).\n${r.out}${r.err}';
    notifyListeners();
    if (r.ok && matrix == null) await retryMatrix();
    await checkUpdates();
  }

  /// Baixa a `main` se o cache ainda não existe. Chamado ao abrir o app.
  Future<void> ensureCache() async {
    if (busy) return;
    if (cacheReady) {
      await checkUpdates();
      return;
    }
    await sync();
  }

  /// Baixa (primeira vez) ou atualiza a `main` no cache.
  Future<void> sync() async {
    busy = true;
    message = cache.downloaded
        ? 'Atualizando os dados do Insper-RISC-V…'
        : 'Baixando os dados do Insper-RISC-V (primeira vez)…';
    notifyListeners();
    final r = cache.downloaded ? await cache.update() : await cache.download();
    busy = false;
    message = r.ok
        ? 'Dados prontos.'
        : 'Falhou (código ${r.code}).\n${r.out}${r.err}\n'
            'Confira a conexão com o github.com e tente de novo em Configurações.';
    await _readCache();
    await checkUpdates();
  }
}
