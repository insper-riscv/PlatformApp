/// O perfil RISC-V e os parâmetros do núcleo, abaixo das extensões.
library;

import 'package:material_ui/material_ui.dart';

import '../core_settings.dart';
import '../forced_choices.dart';
import '../tools/changes.dart';
import '../tools/models.dart';
import 'columns.dart';
import 'core_picker.dart';

/// Os grupos de parâmetros, pelo começo do nome.
const _groups = <(String, List<String>)>[
  ('Multiplicação e divisão', ['MUL_', 'DIV_']),
  ('Privilégio', ['PRIV_']),
  ('Depuração', ['DBG_MODULE', 'DBG_JTAG', 'DBG_TRIGGERS']),
  ('Trace', ['DBG_TRACE']),
];

class CoreSettingsForm extends StatelessWidget {
  const CoreSettingsForm({
    super.key,
    required this.profiles,
    required this.pending,
    required this.onChanged,
    this.onForced,
  });

  final ProfilesInfo profiles;
  final PendingDocument pending;
  final VoidCallback onChanged;

  /// Chamado com as extensões que o botão do perfil ligou.
  final void Function(List<Forced> forced)? onForced;

  Map<dynamic, dynamic> get _core => pending.current['core'] as Map;

  Widget _title(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );

  /// Liga o que o perfil obriga: a base, as extensões e os parâmetros.
  void _complete(RiscvProfile profile, ProfileGap gap) {
    final current = coreFromDefaults(_core)!;
    if (gap.base != null) {
      pending
        ..set(['core', 'xlen'], profile.xlen)
        ..set(['core', 'base'], profile.base);
    }
    var selected = current.selected;
    for (final name in gap.extensions) {
      selected = toggleExtension(profiles, selected, name, true);
    }
    pending.set(['core', 'extensions'], coreExtensions(profiles, selected));
    for (final parameter in profiles.parameters) {
      final allowed = gap.parameters[parameter.name];
      if (allowed != null) setParameter(pending, parameter, allowed.first);
    }
    onChanged();
    onForced?.call([
      for (final name in gap.extensions)
        Forced(name, 'o perfil ${profile.name} precisa dela'),
    ]);
  }

  List<Widget> _profileChoice(BuildContext context) {
    final theme = Theme.of(context);
    final written = writtenProfile(_core);
    final current = coreFromDefaults(_core);
    final matches = profiles.riscvProfiles.where((p) => p.name == written);
    final profile = matches.isEmpty ? null : matches.first;
    final gap = profile == null || current == null
        ? null
        : profileGap(
            profiles,
            profile,
            base: current.base,
            selected: current.selected,
            parameters: writtenParameters(_core),
          );
    return [
      _title(context, 'Perfil RISC-V'),
      DropdownButtonFormField<String>(
        key: ValueKey('riscv-profile:$written'),
        initialValue: profile?.name ?? '',
        decoration: const InputDecoration(
          labelText: 'Perfil que a plataforma declara',
          helperText:
              'Com um perfil, o Tools recusa o núcleo sem o que ele obriga.',
        ),
        items: [
          const DropdownMenuItem(value: '', child: Text('Nenhum')),
          for (final p in profiles.riscvProfiles)
            DropdownMenuItem(value: p.name, child: Text(p.name)),
        ],
        onChanged: (name) {
          setProfile(pending, name == null || name.isEmpty ? null : name);
          onChanged();
        },
      ),
      if (profile != null && gap != null && !gap.isEmpty) ...[
        const SizedBox(height: 8),
        Text(
          'Falta para o ${profile.name}: ${gap.description}.',
          style: TextStyle(color: theme.colorScheme.error),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const ValueKey('complete-profile'),
          onPressed: () => _complete(profile, gap),
          child: const Text('Ligar o que falta'),
        ),
      ],
    ];
  }

  Widget _field(CoreParameter parameter) {
    final value =
        writtenParameters(_core)[parameter.name] ?? parameter.fallback;
    final help = [
      parameter.comment,
      if (parameter.planned) 'Ainda sem hardware.',
    ].join(' ');
    void choose(String text) {
      setParameter(pending, parameter, text);
      onChanged();
    }

    if (parameter.type == 'boolean') {
      return SwitchListTile(
        key: ValueKey('parameter-${parameter.name}'),
        contentPadding: EdgeInsets.zero,
        title: Text(parameter.name),
        subtitle: Text(help),
        value: value == 'true',
        // O que já está ligado pode ser desligado, mesmo sem hardware.
        onChanged: parameter.planned && value != 'true'
            ? null
            : (on) => choose('$on'),
      );
    }
    final offered = [
      ...parameter.values,
      // Um valor fora da lista continua à mostra, para a pessoa trocá-lo.
      if (!parameter.values.contains(value)) value,
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        key: ValueKey('parameter-${parameter.name}:$value'),
        initialValue: value,
        decoration: InputDecoration(
          labelText: parameter.name,
          helperText: help,
          helperMaxLines: 3,
        ),
        items: [
          for (final option in offered)
            DropdownMenuItem(
              value: option,
              enabled:
                  option == parameter.fallback ||
                  !(parameter.planned ||
                      parameter.plannedValues.contains(option)),
              child: Text(option),
            ),
        ],
        onChanged: parameter.planned && value == parameter.fallback
            ? null
            : (text) => choose(text!),
      ),
    );
  }

  List<(String, List<CoreParameter>)> _grouped() {
    final left = [...profiles.parameters];
    final out = <(String, List<CoreParameter>)>[];
    for (final (name, prefixes) in _groups) {
      final found = [
        for (final p in left)
          if (prefixes.any(p.name.startsWith)) p,
      ];
      left.removeWhere(found.contains);
      if (found.isNotEmpty) out.add((name, found));
    }
    if (left.isNotEmpty) out.add(('Outros parâmetros', left));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final groups = _grouped();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (profiles.riscvProfiles.isNotEmpty) ..._profileChoice(context),
        if (groups.isNotEmpty)
          CardGrid(
            minWidth: 420,
            children: [
              for (final (name, parameters) in groups)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _title(context, name),
                    for (final parameter in parameters) _field(parameter),
                  ],
                ),
            ],
          ),
      ],
    );
  }
}
