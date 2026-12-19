/// Os parâmetros e o perfil RISC-V do bloco `core`.
///
/// O que existe, os valores e o que cada perfil obriga vêm do `describe`. O
/// app só mostra e escreve; quem confere as combinações é o Tools.
library;

import 'tools/changes.dart';
import 'tools/models.dart';
import 'widgets/core_picker.dart' show effectiveSelection;

/// O nome que o `platform.yaml` dá aos parâmetros do núcleo.
const _parameters = 'parameters';
const _profile = 'riscv_profile';

/// Os parâmetros escritos no bloco [core], como texto.
Map<String, String> writtenParameters(Object? core) {
  final found = core is Map ? core[_parameters] : null;
  return {
    if (found is Map)
      for (final e in found.entries) '${e.key}': '${e.value}',
  };
}

/// O perfil RISC-V escrito no bloco [core], ou null.
String? writtenProfile(Object? core) {
  final found = core is Map ? core[_profile] : null;
  return found == null ? null : '$found';
}

/// [text] no tipo que o `platform.yaml` espera para [parameter].
Object parameterValue(CoreParameter parameter, String text) {
  if (parameter.type == 'boolean') return text == 'true';
  return int.tryParse(text) ?? text;
}

/// Escreve um parâmetro. O padrão não precisa ficar no arquivo, e um bloco
/// `parameters` que esvazia sai junto.
void setParameter(
  PendingDocument pending,
  CoreParameter parameter,
  String text,
) {
  final path = ['core', _parameters, parameter.name];
  if (text != parameter.fallback) {
    pending.set(path, parameterValue(parameter, text));
    return;
  }
  pending.revert(path);
  pending.delete(path);
  final rest = valueAt(pending.current, ['core', _parameters]);
  if (rest is Map && rest.isEmpty) {
    pending.delete(['core', _parameters]);
  }
}

/// Escreve ou tira o perfil.
void setProfile(PendingDocument pending, String? name) {
  const path = ['core', _profile];
  if (name != null) {
    pending.set(path, name);
    return;
  }
  pending.revert(path);
  pending.delete(path);
}

/// O que falta ao núcleo para ser o [profile].
class ProfileGap {
  const ProfileGap({
    this.base,
    this.extensions = const [],
    this.parameters = const {},
  });

  /// A base pedida, como `rv32i`, quando a escolhida é outra.
  final String? base;

  /// As extensões obrigatórias que não estão ligadas.
  final List<String> extensions;

  /// Os parâmetros fora dos valores que o perfil aceita.
  final Map<String, List<String>> parameters;

  bool get isEmpty => base == null && extensions.isEmpty && parameters.isEmpty;

  /// A lista para a pessoa.
  String get description => [
    if (base != null) 'base ${base!.toUpperCase()}',
    ...extensions,
    for (final e in parameters.entries) '${e.key} ${e.value.join(' ou ')}',
  ].join(', ');
}

/// Compara o que o perfil obriga com o que o núcleo tem.
ProfileGap profileGap(
  ProfilesInfo profiles,
  RiscvProfile profile, {
  required String base,
  required Set<String> selected,
  required Map<String, String> parameters,
}) {
  final wanted = 'rv${profile.xlen}${profile.base.toLowerCase()}';
  final has = effectiveSelection(profiles, selected);
  final fallbacks = {for (final p in profiles.parameters) p.name: p.fallback};
  return ProfileGap(
    base: base == wanted ? null : wanted,
    extensions: [
      for (final e in profile.requires)
        if (!has.contains(e)) e,
    ],
    parameters: {
      for (final e in profile.parameters.entries)
        if (!e.value.contains(parameters[e.key] ?? fallbacks[e.key]))
          e.key: e.value,
    },
  );
}
