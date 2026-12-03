/// Configurações guardadas no computador.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class Settings {
  Settings({required this.projects, this.baseSource = ''});

  /// Pasta onde os projetos novos são criados.
  String projects;

  /// Origem da base (URL ou pasta); vazio usa a `Platform` do GitHub.
  String baseSource;

  static String get defaultProjects =>
      p.join(Platform.environment['HOME'] ?? '', 'Insper-Projects');

  /// Leva as preferências guardadas sob o identificador anterior do app para
  /// a pasta do atual, se ela ainda não as tem.
  static void migratePreferences([Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    final data = env['XDG_DATA_HOME'];
    final home = data != null && data.isNotEmpty
        ? data
        : p.join(env['HOME'] ?? '', '.local', 'share');
    const file = 'shared_preferences.json';
    final old = File(p.join(home, 'br.insper.riscv.platform_app', file));
    final current = File(p.join(home, 'br.insper.riscv.PlatformApp', file));
    if (!old.existsSync() || current.existsSync()) return;
    try {
      current.parent.createSync(recursive: true);
      old.copySync(current.path);
    } on FileSystemException {
      // Sem as preferências antigas o app abre com os padrões.
    }
  }

  static Future<Settings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return Settings(
      projects: prefs.getString('projects') ?? defaultProjects,
      baseSource: prefs.getString('base-source') ?? '',
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('projects', projects);
    await prefs.setString('base-source', baseSource);
  }
}
