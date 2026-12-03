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
