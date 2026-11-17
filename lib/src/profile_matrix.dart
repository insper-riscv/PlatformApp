/// A matriz de perfis do núcleo: bases, extensões e o conjunto de nomes
/// válidos. Quem decide o que é válido é o Tools
/// (`riscv-tools profiles --spec Core/profiles/matrix.yaml`); o app só
/// compõe o nome e confere se ele está na lista do Tools.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'tools.dart';

class ProfileMatrix {
  ProfileMatrix(this.bases, this.extensions, this.valid,
      {this.implies = const {}});

  /// O que cada extensão já inclui: `Zihpm` e `Zicntr` incluem `Zicsr`
  /// (campo `implies` do `matrix.yaml`), e `M` inclui `Zmmul` (o cabeçalho
  /// do `matrix.yaml` diz isso, mas não como dado).
  final Map<String, Set<String>> implies;

  /// As extensões que [selected] já inclui e que, por isso, não se
  /// escolhem à parte.
  Set<String> implied(Set<String> selected) => {
        for (final e in selected) ...?implies[e],
      }..removeAll(selected);

  /// `rv32i`, `rv32e`.
  final List<String> bases;

  /// Extensões na ordem do nome do perfil (a ordem do `matrix.yaml`).
  final List<String> extensions;

  /// Todos os nomes de perfil válidos.
  final Set<String> valid;

  /// O Core já tem bases RV64 na matriz (nomes `rv64…` na lista do Tools).
  late final bool hasRealRv64 = valid.any((n) => n.startsWith('rv64'));

  /// O Tools aceita este perfil (está na lista dele). Perfis `rv64…` só
  /// passam depois que o `matrix.yaml` do Core ganhar as bases RV64.
  bool supported(String profile) => valid.contains(profile);

  /// A combinação é permitida pelas regras das extensões. As regras não
  /// dependem da largura (XLEN), então enquanto a matriz do Core só tem
  /// RV32, um nome `rv64…` vale o que o `rv32…` correspondente vale.
  bool isValid(String profile) {
    if (valid.contains(profile)) return true;
    if (profile.startsWith('rv64') && !hasRealRv64) {
      return valid.contains('rv32${profile.substring(4)}');
    }
    return false;
  }

  /// A extensão que vira letra no nome da base (`rv32i` + M = `rv32im`).
  static const letterExtension = 'M';

  /// Monta a matriz do texto do `matrix.yaml` e dos nomes válidos que o
  /// Tools lista. Null se o texto não tem o formato esperado.
  static ProfileMatrix? fromYaml(String text, Set<String> valid) {
    final doc = loadYaml(text);
    if (doc is! YamlMap || doc['bases'] is! YamlList || doc['extensions'] is! YamlList) {
      return null;
    }
    final extList = (doc['extensions'] as YamlList).cast<YamlMap>();
    final bases = [for (final b in doc['bases'] as YamlList) '${(b as YamlMap)['name']}'];
    // A base RV64 já está no pacote de configuração (IS_64); enquanto a
    // matriz do Core não a tem, o app a oferece e marca como não suportada.
    if (!bases.any((b) => b.startsWith('rv64'))) bases.addAll(['rv64i', 'rv64e']);
    final exts = [for (final e in extList) '${e['name']}'];
    // Genérico (has_zicsr) para nome (Zicsr), para ler o `implies`.
    final byGeneric = {for (final e in extList) '${e['generic']}': '${e['name']}'};
    final implies = <String, Set<String>>{
      for (final e in extList)
        if (e['implies'] is YamlList)
          '${e['name']}': {
            for (final g in e['implies'] as YamlList)
              if (byGeneric['$g'] != null) byGeneric['$g']!,
          },
      // O cabeçalho do matrix.yaml: "as M implies Zmmul".
      if (exts.contains('M') && exts.contains('Zmmul')) 'M': {'Zmmul'},
    };
    return ProfileMatrix(bases, exts, valid, implies: implies);
  }

  /// Lê o `matrix.yaml` e pede ao Tools a lista de nomes válidos.
  static Future<ProfileMatrix?> load(String repo, ToolsRunner runner) async {
    final file = File(p.join(repo, 'Core', 'profiles', 'matrix.yaml'));
    if (!file.existsSync()) return null;
    final r = await runner.run(
      ['profiles', '--spec', 'Core/profiles/matrix.yaml', '--format', 'names'],
      cwd: repo,
      mounts: [repo],
    );
    if (!r.ok) return null;
    final names = r.out.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toSet();
    if (names.isEmpty) return null;
    return fromYaml(file.readAsStringSync(), names);
  }

  /// Nome do perfil de uma base e de um conjunto de extensões.
  String name(String base, Set<String> selected) {
    final buffer = StringBuffer(base);
    if (selected.contains(letterExtension)) buffer.write('m');
    for (final e in extensions) {
      if (e != letterExtension && selected.contains(e)) buffer.write('_${e.toLowerCase()}');
    }
    return '$buffer';
  }

  /// Base e extensões de um nome válido, ou null.
  ({String base, Set<String> extensions})? parse(String profile) {
    if (!isValid(profile)) return null;
    final tokens = profile.split('_');
    final head = tokens.first;
    final base = bases.firstWhere(head.startsWith, orElse: () => '');
    if (base.isEmpty) return null;
    final selected = <String>{};
    if (head.length > base.length) selected.add(letterExtension);
    for (final t in tokens.skip(1)) {
      selected.addAll(extensions.where((e) => e.toLowerCase() == t));
    }
    return (base: base, extensions: selected);
  }

  /// O novo conjunto ao alternar [ext], ou null se nenhuma combinação
  /// válida resulta. Se o conjunto fica inválido (extensões que se
  /// excluem), tenta tirar uma das já escolhidas.
  Set<String>? toggle(String base, Set<String> selected, String ext) {
    final next = {...selected};
    if (!next.remove(ext)) next.add(ext);
    if (isValid(name(base, next))) return next;
    if (selected.contains(ext)) return null;
    for (final other in selected) {
      final alt = {...next}..remove(other);
      if (isValid(name(base, alt))) return alt;
    }
    return null;
  }
}

/// Largura (`type`), base e extensões do bloco `core:` do `platform.yaml`
/// vistas como o seletor as usa: o nome do perfil da matriz e os extras
/// (as extensões que a matriz não lista, como Interrupts e AccessFaults).
({String profile, Set<String> extras})? coreToPicker(Map<String, dynamic> core, ProfileMatrix matrix) {
  final type = core['type'];
  final base = '${core['base'] ?? ''}'.toLowerCase();
  if ((type != 32 && type != 64) || (base != 'i' && base != 'e')) return null;
  final canonical = {for (final e in matrix.extensions) e.toLowerCase(): e};
  final selected = <String>{};
  final extras = <String>{};
  for (final raw in (core['extensions'] as List?) ?? const []) {
    final name = '$raw';
    final known = canonical[name.toLowerCase()];
    if (known != null) {
      selected.add(known);
    } else {
      extras.add(name);
    }
  }
  // O Tools normaliza: M inclui Zmmul, e Zicntr e Zihpm incluem Zicsr.
  final included = {for (final e in selected) ...?matrix.implies[e]};
  selected.removeAll(included);
  return (profile: matrix.name('rv$type$base', selected), extras: extras);
}

/// O bloco `core:` de um perfil da matriz mais os [extras]: `type`, `base` e
/// `extensions` (as da matriz, na ordem dela, e depois os extras). Null se
/// o [profile] não é um nome que a matriz entende.
Map<String, dynamic>? coreFromPicker(String profile, Set<String> extras, ProfileMatrix matrix) {
  final parsed = matrix.parse(profile);
  if (parsed == null) return null;
  final type = int.parse(parsed.base.substring(2, 4));
  final letter = parsed.base.endsWith('e') ? 'E' : 'I';
  return {
    'type': type,
    'base': letter,
    'extensions': [
      for (final e in matrix.extensions)
        if (parsed.extensions.contains(e)) e,
      ...extras,
    ],
  };
}
