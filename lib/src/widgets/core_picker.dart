/// A escolha do núcleo de um projeto novo: a base e as extensões da matriz que
/// o `describe` publica, até formar um dos perfis válidos.
library;

import 'package:material_ui/material_ui.dart';

import '../tools/models.dart';

/// As extensões que um nome de perfil (`rv32imc_zicsr`) liga.
Set<String> _tokens(String profile, String base) {
  final parts = profile.substring(base.length).split('_');
  return {...parts.first.split(''), ...parts.skip(1)}..remove('');
}

/// O perfil válido com exatamente a [base] e as [extensions], ou null.
String? matchProfile(
  ProfilesInfo profiles,
  String base,
  Set<String> extensions,
) {
  final wanted = {for (final e in extensions) e.toLowerCase()};
  for (final name in profiles.valid) {
    if (!name.startsWith(base)) continue;
    final found = _tokens(name, base);
    if (found.length == wanted.length && found.containsAll(wanted)) return name;
  }
  return null;
}

/// Liga ou desliga [name]. Ligar desliga as que a matriz não deixa junto; o
/// que a extensão implica já vem com ela e não entra no nome do perfil.
Set<String> toggleExtension(
  ProfilesInfo profiles,
  Set<String> selected,
  String name,
  bool on,
) {
  final out = {...selected};
  if (!on) return out..remove(name);
  for (final group in profiles.mutuallyExclusive) {
    if (group.contains(name)) out.removeAll(group);
  }
  return out..add(name);
}

class CorePicker extends StatelessWidget {
  const CorePicker({
    super.key,
    required this.profiles,
    required this.base,
    required this.selected,
    required this.onChanged,
  });

  final ProfilesInfo profiles;
  final String base;
  final Set<String> selected;
  final void Function(String base, Set<String> selected) onChanged;

  @override
  Widget build(BuildContext context) {
    final profile = matchProfile(profiles, base, selected);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final b in profiles.bases)
              ChoiceChip(
                label: Text(b),
                selected: b == base,
                onSelected: (_) => onChanged(b, selected),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final e in profiles.extensions)
              FilterChip(
                label: Text(e.name),
                selected: selected.contains(e.name),
                onSelected: (on) => onChanged(
                  base,
                  toggleExtension(profiles, selected, e.name, on),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          profile ??
              'A matriz do núcleo não tem um perfil com essa combinação.',
          key: const ValueKey('core-profile'),
          style: profile == null
              ? TextStyle(color: Theme.of(context).colorScheme.error)
              : const TextStyle(fontFamily: 'monospace'),
        ),
      ],
    );
  }
}
