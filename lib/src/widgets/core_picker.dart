/// A escolha do núcleo de um projeto novo: a base e as extensões por
/// categoria. As da matriz formam o perfil; as outras são os `extras`.
library;

import 'package:material_ui/material_ui.dart';

import '../forced_choices.dart';
import '../tools/models.dart';
import 'columns.dart';

/// As categorias do `config_pkg` (Common-Components), na mesma ordem.
const _categories = <(String, List<String>)>[
  ('Extensões de memória', ['Zicclsm', 'Zifencei', 'Ztso']),
  ('Extensões do conjunto de instruções I', ['Zimop', 'Zicond', 'Zilsd']),
  ('Extensões MISA', ['Zmmul', 'M']),
  (
    'Extensões de controle e status',
    [
      'Zicsr',
      'Interrupts',
      'AccessFaults',
      'Zicntr',
      'Zihpm',
      'Sscofpmf',
      'U',
      'Smepmp',
      'Smrnmi',
      'Sdext',
      'Sdtrig',
    ],
  ),
  ('Extensões Hint', ['Zihintntl', 'Zihintpause']),
  (
    'Manipulação de bits',
    ['B', 'Zba', 'Zbb', 'Zbs', 'Zbc', 'Zbkb', 'Zbkc', 'Zbkx'],
  ),
  (
    'Instruções comprimidas',
    ['C', 'Zca', 'Zcb', 'Zcmp', 'Zcmt', 'Zcmop', 'Zce', 'Zclsd'],
  ),
];

/// O que cada extensão acrescenta ao núcleo.
const _info = {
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
  'Zihintntl':
      'ntl.*: dicas de que o próximo acesso à memória não será reaproveitado.',
  'Zihintpause': 'pause: reduz o ritmo do núcleo em laços de espera.',
  'Ztso': 'Ordem de memória total store ordering.',
  'Zilsd': 'ld e sd em pares de registradores de 32 bits; só em RV32.',
  'U': 'Modo usuário.',
  'Smepmp': 'PMP que também restringe o modo máquina; precisa de PMP.',
  'Smrnmi': 'Interrupções não mascaráveis retomáveis.',
  'Sdext': 'Modo de depuração, com parada e passo a passo.',
  'Sdtrig': 'Gatilhos de depuração.',
  'B': 'Zba, Zbb e Zbs juntas.',
  'Zba': 'Geração de endereços.',
  'Zbb': 'Manipulação básica de bits.',
  'Zbs': 'Instruções de um bit.',
  'Zbc': 'Multiplicação sem transporte.',
  'Zbkb': 'Manipulação de bits para criptografia.',
  'Zbkc': 'Multiplicação sem transporte para criptografia.',
  'Zbkx': 'Permutação por tabela.',
  'C': 'Instruções comprimidas; é o Zca sem ponto flutuante.',
  'Zca': 'Instruções comprimidas de inteiros.',
  'Zcb': 'Mais instruções comprimidas.',
  'Zcmp': 'push, pop e movimentos em par.',
  'Zcmt': 'Salto por tabela.',
  'Zcmop': 'Operações reservadas comprimidas.',
  'Zce': 'Zca, Zcb, Zcmp e Zcmt juntas.',
  'Zclsd': 'ld e sd comprimidas; só em RV32.',
};

const _needs = extensionNeeds;

/// A matriz diz que M implica Zmmul só no cabeçalho, não como dado.
const _alsoImplies = {
  'M': ['Zmmul'],
};

/// Se o `address_bits` do documento é menor que o XLEN do núcleo.
bool hasNarrowAddress(Map<dynamic, dynamic> document) {
  final bits = document['address_bits'];
  final core = document['core'];
  final xlen = core is Map && core['xlen'] == 64 ? 64 : 32;
  return bits is int && bits < xlen;
}

/// A base `rv32i` e as extensões do bloco `core` de um padrão da base.
({String base, Set<String> selected})? coreFromDefaults(Object? core) {
  if (core is! Map) return null;
  return (
    base: 'rv${core['xlen']}${'${core['base']}'.toLowerCase()}',
    selected: {for (final e in core['extensions'] as List? ?? const []) '$e'},
  );
}

/// As extensões que o nome do perfil `rv32imc_zicsr` liga.
Set<String> _tokens(String profile, String base) {
  final parts = profile.substring(base.length).split('_');
  return {...parts.first.split(''), ...parts.skip(1)}..remove('');
}

/// As extensões que [selected] já inclui.
Set<String> _implied(ProfilesInfo profiles, Set<String> selected) => {
  for (final e in selected) ...?profiles.implies[e],
  for (final e in selected) ...?_alsoImplies[e],
};

/// Tudo o que o núcleo tem com [selected]: as marcadas e o que elas incluem,
/// em cadeia.
Set<String> effectiveSelection(ProfilesInfo profiles, Set<String> selected) {
  var out = {...selected};
  while (true) {
    final more = {...out, ..._implied(profiles, out)};
    if (more.length == out.length) return out;
    out = more;
  }
}

/// O perfil válido com a [base] e as extensões da matriz que há em
/// [extensions], ou null. Os extras não entram no nome.
String? matchProfile(
  ProfilesInfo profiles,
  String base,
  Set<String> extensions,
) {
  // Um extra não entra no nome, mas o que ele liga na matriz entra.
  final listed = {
    ...extensions,
    for (final e in extensions)
      if (profiles.extras.contains(e)) ...?profiles.implies[e],
  }.difference(profiles.extras.toSet());
  final implied = _implied(profiles, listed);
  final wanted = {
    for (final e in listed)
      if (!implied.contains(e)) e.toLowerCase(),
  };
  for (final name in profiles.valid) {
    if (!name.startsWith(base)) continue;
    final found = _tokens(name, base);
    if (found.length == wanted.length && found.containsAll(wanted)) return name;
  }
  return null;
}

/// A lista de `core.extensions`: as da matriz, na ordem dela, e os extras.
List<String> coreExtensions(ProfilesInfo profiles, Set<String> selected) => [
  for (final e in profiles.extensions)
    if (selected.contains(e.name)) e.name,
  for (final e in profiles.extras)
    if (selected.contains(e)) e,
];

/// Liga ou desliga [name]. Ligar desliga as que a matriz não deixa junto,
/// e o que uma extra precisa é ligado junto.
Set<String> toggleExtension(
  ProfilesInfo profiles,
  Set<String> selected,
  String name,
  bool on,
) {
  final out = {...selected};
  void add(String x) {
    for (final group in profiles.mutuallyExclusive) {
      if (group.contains(x)) out.removeAll(group);
    }
    out.add(x);
  }

  if (on) {
    add(name);
  } else {
    out.remove(name);
  }
  var changed = true;
  while (changed) {
    changed = false;
    for (final x in [...out]) {
      for (final r in _needs[x] ?? const <String>[]) {
        if (!out.contains(r) && !_implied(profiles, out).contains(r)) {
          add(r);
          changed = true;
        }
      }
    }
  }
  return out..removeAll(_implied(profiles, out));
}

class CorePicker extends StatelessWidget {
  const CorePicker({
    super.key,
    required this.profiles,
    required this.base,
    required this.selected,
    required this.onChanged,
    this.narrowAddress = false,
    this.required = const {},
    this.onForced,
  });

  /// Chamado quando uma escolha liga ou desliga outras extensões junto (o `M`
  /// leva o `Zmmul` embora, o `Interrupts` liga o `Zicsr`), para a página
  /// avisar a pessoa.
  final void Function(List<Forced> forced)? onForced;

  /// As extensões que o resto da plataforma obriga, com o motivo de cada uma
  /// (a memória de instruções no barramento pede o Zifencei, por exemplo).
  /// Ficam ligadas e travadas.
  final Map<String, String> required;

  /// O addr_t é mais estreito que o XLEN, então o núcleo precisa de
  /// AccessFaults, que fica ligada e travada.
  final bool narrowAddress;

  final ProfilesInfo profiles;
  final String base;
  final Set<String> selected;
  final void Function(String base, Set<String> selected) onChanged;

  /// Quem já inclui [name], que então aparece marcada e travada.
  String? _lockedBy(String name) {
    final forced = {
      if (narrowAddress)
        'AccessFaults': 'o barramento de endereços (addr_t) menor que o XLEN',
      ...required,
    };
    final all = {...selected, ...forced.keys};
    final by = [
      for (final e in all)
        if (_implied(profiles, {e}).contains(name) ||
            (_needs[e]?.contains(name) ?? false))
          e,
      ?forced[name],
    ];
    return by.isEmpty ? null : by.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final offered = {
      for (final e in profiles.extensions) e.name,
      ...profiles.extras,
    };
    final categorized = {for (final c in _categories) ...c.$2};
    final categories = [
      ..._categories,
      ('Outras extensões', [...offered.difference(categorized)]),
    ];
    // O RV64 aparece desabilitado de fato só na criação: a matriz ainda não
    // o tem.
    final bases = [
      ...profiles.bases,
      for (final b in ['rv64i', 'rv64e'])
        if (!profiles.bases.contains(b)) b,
    ];

    Widget title(String text) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(text, style: theme.textTheme.titleSmall),
    );

    Widget chip(String name) {
      final locked = _lockedBy(name);
      return Tooltip(
        message: [
          _info[name] ?? name,
          if (locked != null) 'Já incluída por $locked',
        ].join('\n'),
        child: FilterChip(
          key: ValueKey('core-$name'),
          label: Text(name),
          selected: locked != null || selected.contains(name),
          onSelected: locked != null
              ? null
              : (on) {
                  final chosen = toggleExtension(profiles, selected, name, on);
                  onChanged(base, chosen);
                  final forced = explainToggle(
                    clicked: name,
                    before: selected,
                    after: chosen,
                    on: on,
                    impliedByClicked: {
                      ...?profiles.implies[name],
                      ...?_alsoImplies[name],
                    },
                    excludedByClicked: {
                      for (final group in profiles.mutuallyExclusive)
                        if (group.contains(name)) ...group,
                    },
                  );
                  if (forced.isNotEmpty) onForced?.call(forced);
                },
        ),
      );
    }

    String? notice;
    if (!profiles.bases.contains(base)) {
      notice = 'O Tools ainda não aceita RV64. O projeto só pode ser criado em RV32.';
    } else if (base.endsWith('e')) {
      notice =
          'Base E: só 16 registradores (x0 a x15). O código precisa ser '
          'compilado para a ABI ilp32e.';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title('Base'),
        SegmentedButton<String>(
          segments: [
            for (final b in bases)
              ButtonSegment(value: b, label: Text(b.toUpperCase())),
          ],
          selected: {base},
          onSelectionChanged: (s) => onChanged(s.first, selected),
        ),
        if (notice != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(notice, style: theme.textTheme.bodySmall),
          ),
        // As categorias dividem a largura da janela.
        CardGrid(
          minWidth: 420,
          children: [
            for (final (name, extensions) in categories)
              if (extensions.any(offered.contains))
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title(name),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final e in extensions)
                          if (offered.contains(e)) chip(e),
                      ],
                    ),
                  ],
                ),
          ],
        ),
        if (profiles.bases.contains(base) &&
            matchProfile(profiles, base, selected) == null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'A matriz do núcleo não tem um perfil com essa combinação.',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
      ],
    );
  }
}
