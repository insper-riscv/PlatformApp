import 'package:material_ui/material_ui.dart';

import '../profile_matrix.dart';

/// As categorias do `config_pkg` (Common-Components), na mesma ordem.
/// Uma extensão da matriz do Core entra no perfil; as outras (Interrupts,
/// Sscofpmf, Zihintntl, Zihintpause) são `extras` do `platform.yaml`.
const coreCategories = <(String, List<String>)>[
  ('Extensões de memória', ['Zicclsm', 'Zifencei']),
  ('Extensões do conjunto de instruções I', ['Zimop', 'Zicond']),
  ('Extensões MISA', ['Zmmul', 'M']),
  ('Extensões de controle e status', ['Zicsr', 'Interrupts', 'AccessFaults', 'Zicntr', 'Zihpm', 'Sscofpmf']),
  ('Extensões Hint', ['Zihintntl', 'Zihintpause']),
];

/// Aviso de uma base, ou null se não há. A base E tem 16 registradores.
String? baseNotice(String base) {
  if (!base.endsWith('e')) return null;
  final xlen = base.startsWith('rv64') ? 64 : 32;
  return 'Base E: só 16 registradores de uso geral (x0 a x15), em vez dos 32 '
      'da base I. O código precisa ser '
      'compilado para a base E (ABI ${xlen == 64 ? 'lp64e' : 'ilp32e'}); '
      'programas feitos para a base I não rodam.';
}

/// O que cada extensão acrescenta ao núcleo (a descrição das constantes
/// `HAS_*` do `config_pkg`).
const extensionInfo = <String, String>{
  'Zicclsm': 'Suporte a endereçamento desalinhado.',
  'Zifencei': 'Instrução fence.i, que sincroniza a busca de instruções.',
  'Zimop': 'mop.r.n e mop.rr.n escrevem zero em rd e nunca geram exceção.',
  'Zicond': 'czero.eqz zera rd se rs2 for zero; czero.nez, se não for.',
  'Zmmul': 'Adiciona multiplicação.',
  'M': 'Adiciona divisão.',
  'Zicsr': 'Registradores de controle e status e exceções do modo máquina.',
  'Interrupts': 'Interrupções de máquina, com os registradores mip e mie.',
  'AccessFaults': 'Gera falha de acesso para endereços fora do mapa.',
  'Zicntr': 'Contadores mcycle, minstret e time.',
  'Zihpm': 'Contadores de eventos de desempenho.',
  'Sscofpmf': 'Interrupção de estouro do contador de eventos.',
  'Zihintntl': 'ntl.*: dicas de que o próximo acesso à memória não será reaproveitado.',
  'Zihintpause': 'pause: dica para reduzir o ritmo do núcleo em laços de espera.',
};

/// Texto do balão de uma extensão: o que ela acrescenta e, se houver, uma
/// observação (o que ela exige ou quem já a inclui).
String extensionTooltip(String name, [String? note]) {
  final info = extensionInfo[name] ?? name;
  return note == null || note.isEmpty ? info : '$info\n$note';
}

/// O que cada extra inclui, ligado junto quando ele é escolhido (o `check_isa`
/// do `config_pkg` confere de novo na elaboração).
const extraNeeds = <String, List<String>>{
  'Interrupts': ['Zicsr'],
  'AccessFaults': ['Zicsr'],
  'Sscofpmf': ['Zihpm', 'Interrupts'],
};

/// Escolha do núcleo: a base (RV32/RV64, I/E) e as extensões por
/// categoria. O nome do perfil sai da matriz do Tools e não aparece.
class CorePicker extends StatelessWidget {
  const CorePicker({
    super.key,
    required this.matrix,
    required this.profile,
    required this.extras,
    required this.onChanged,
    this.forced = const {},
  });

  final ProfileMatrix matrix;
  final String profile;
  final Set<String> extras;

  /// Extensões que o projeto exige e não podem ser desligadas, com o motivo
  /// (por exemplo Zifencei, porque a memória de inicialização executa fence.i).
  final Map<String, String> forced;

  /// Novo perfil e novos extras. Os extras que perderam o que exigem já
  /// vêm removidos.
  final void Function(String profile, Set<String> extras) onChanged;

  /// Garante em [sel] a extensão [r] do perfil: não faz nada se ela já está
  /// escolhida ou incluída por outra; senão a liga (trocando a que a
  /// exclui). Null se nenhuma combinação válida a inclui.
  Set<String>? _ensure(String base, Set<String> sel, String r) {
    if (sel.contains(r) || matrix.implied(sel).contains(r)) return sel;
    return matrix.toggle(base, sel, r);
  }

  /// Liga o extra [e] e tudo que ele inclui: as extensões do perfil
  /// (Interrupts liga o Zicsr; Sscofpmf liga o Zihpm) e os outros extras
  /// (Sscofpmf liga o Interrupts). Null se algo não puder ser ligado.
  ({Set<String> selected, Set<String> extras})? _enable(
      String base, Set<String> selected, Set<String> extras, String e) {
    var sel = {...selected};
    final ex = {...extras};
    bool add(String x) {
      for (final r in extraNeeds[x] ?? const <String>[]) {
        if (matrix.extensions.contains(r)) {
          final next = _ensure(base, sel, r);
          if (next == null) return false;
          sel = next;
        } else if (!ex.contains(r) && !add(r)) {
          return false;
        }
      }
      ex.add(x);
      return true;
    }

    return add(e) ? (selected: sel, extras: ex) : null;
  }

  /// Depois de mudar o perfil, religa o que os extras ligados incluem
  /// (tirar o Zicntr, que dava o Zicsr, liga o Zicsr para o Interrupts) e
  /// desliga o extra que não pode mais ser atendido.
  ({Set<String> selected, Set<String> extras}) _resolve(
      String base, Set<String> selected, Set<String> extras) {
    var sel = {...selected};
    final ex = {...extras};
    for (final e in [...ex]) {
      for (final r in extraNeeds[e] ?? const <String>[]) {
        if (!matrix.extensions.contains(r)) continue;
        final next = _ensure(base, sel, r);
        if (next == null) {
          ex.remove(e);
          break;
        }
        sel = next;
      }
    }
    return (selected: sel, extras: ex);
  }

  @override
  Widget build(BuildContext context) {
    final parsed = matrix.parse(profile) ?? (base: matrix.bases.first, extensions: <String>{});
    final base = parsed.base;
    final selected = parsed.extensions;
    final implied = matrix.implied(selected);
    final theme = Theme.of(context);

    // Extensões que nenhuma categoria cita, para não sumirem.
    final known = {for (final c in coreCategories) ...c.$2};
    final categories = [
      ...coreCategories,
      if (matrix.extensions.any((e) => !known.contains(e)))
        ('Outras extensões', [for (final e in matrix.extensions) if (!known.contains(e)) e]),
    ];

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Base', style: theme.textTheme.titleSmall),
      const SizedBox(height: 8),
      SegmentedButton<String>(
        segments: [for (final b in matrix.bases) ButtonSegment(value: b, label: Text(b.toUpperCase()))],
        selected: {base},
        onSelectionChanged: (s) {
          final next = matrix.name(s.first, selected);
          _emit(s.first, matrix.isValid(next) ? selected : <String>{}, extras);
        },
      ),
      if (baseNotice(base) case final notice?)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.info_outline, size: 18, color: theme.colorScheme.onPrimaryContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(notice,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onPrimaryContainer)),
            ),
          ]),
        ),
      if (!matrix.supported(matrix.name(base, selected)))
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'O Tools ainda não aceita RV64: a matriz do Core só tem bases RV32. '
            'A escolha fica salva aqui, mas o projeto só pode ser criado em RV32.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
          ),
        ),
      for (final (title, names) in categories) ...[
        const SizedBox(height: 16),
        Text(title, style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final e in names) _chip(e, base, selected, implied),
        ]),
      ],
    ]);
  }

  /// Quem trava a extensão [e] (que então aparece marcada e desabilitada):
  /// uma extensão do perfil que a inclui (M inclui Zmmul; Zihpm e Zicntr
  /// incluem Zicsr) ou um extra ligado que a inclui (Interrupts inclui Zicsr).
  String? _lockedBy(String e, Set<String> selected, Set<String> implied) {
    if (implied.contains(e)) {
      return selected.where((s) => matrix.implies[s]?.contains(e) ?? false).join(', ');
    }
    for (final x in extras) {
      if ((extraNeeds[x] ?? const []).contains(e)) return x;
    }
    return null;
  }

  /// Entrega o novo perfil e os extras, religando antes as extensões que o
  /// projeto exige (a troca de base ou de extensão não as pode tirar).
  void _emit(String base, Set<String> sel, Set<String> ex) {
    var next = sel;
    for (final f in forced.keys) {
      next = _ensure(base, next, f) ?? next;
    }
    onChanged(matrix.name(base, next), ex);
  }

  Widget _chip(String e, String base, Set<String> selected, Set<String> implied) {
    if (forced.containsKey(e)) {
      return Tooltip(
        message: extensionTooltip(e, forced[e]),
        child: FilterChip(label: Text(e), selected: true, onSelected: null),
      );
    }
    final locked = _lockedBy(e, selected, implied);
    final isExtra = !matrix.extensions.contains(e);
    if (locked != null) {
      return Tooltip(
        message: extensionTooltip(e, 'Já incluída por $locked'),
        child: FilterChip(label: Text(e), selected: true, onSelected: null),
      );
    }
    if (isExtra) {
      final on = extras.contains(e);
      final turnedOn = on ? null : _enable(base, selected, extras, e);
      return Tooltip(
        message: extensionTooltip(e, on || turnedOn != null ? _addsNote(e, selected, implied) : 'Indisponível com as extensões atuais'),
        child: FilterChip(
          label: Text(e),
          selected: on,
          onSelected: !on && turnedOn == null
              ? null
              : (_) {
                  if (on) {
                    _emit(base, selected, {...extras}..remove(e));
                  } else {
                    _emit(base, turnedOn!.selected, turnedOn.extras);
                  }
                },
        ),
      );
    }
    final result = matrix.toggle(base, selected, e);
    final isOn = selected.contains(e);
    return Tooltip(
      message: extensionTooltip(e),
      child: FilterChip(
        label: Text(e),
        selected: isOn,
        onSelected: result == null && !isOn
            ? null
            : (_) {
                if (result == null) return;
                final fixed = _resolve(base, result, extras);
                _emit(base, fixed.selected, fixed.extras);
              },
      ),
    );
  }

  /// Nota do balão de um extra: o que ele liga junto.
  String? _addsNote(String e, Set<String> selected, Set<String> implied) {
    final adds = [
      for (final r in extraNeeds[e] ?? const <String>[])
        if (!selected.contains(r) && !implied.contains(r) && !extras.contains(r)) r,
    ];
    return adds.isEmpty || extras.contains(e) ? null : 'Liga também ${adds.join(' e ')}.';
  }
}

/// Liga o extra [name] no núcleo ([profile] e [extras]) e tudo que ele
/// inclui, como o clique no chip faz. Null se não há combinação válida.
({String profile, Set<String> extras})? enableExtra(
    ProfileMatrix matrix, String profile, Set<String> extras, String name) {
  final parsed = matrix.parse(profile);
  if (parsed == null) return null;
  final picker = CorePicker(matrix: matrix, profile: profile, extras: extras, onChanged: (a, b) {});
  final r = picker._enable(parsed.base, parsed.extensions, extras, name);
  return r == null ? null : (profile: matrix.name(parsed.base, r.selected), extras: r.extras);
}
