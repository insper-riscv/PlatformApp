/// As extensões que o resto da plataforma obriga o núcleo a ter.
///
/// O Tools recusa (`platform check`) uma plataforma que precisa de uma
/// extensão e não a tem. O app liga a extensão sozinho, como faz o Zmmul com o
/// M, e a deixa travada na página do Core enquanto a precisão durar.
library;

import 'forced_choices.dart';
import 'memory_types.dart';
import 'tools/changes.dart';
import 'widgets/core_picker.dart' show hasNarrowAddress;

/// O que da memória de instruções e da RAM obriga o `Zifencei` (V-I2): a busca
/// pode guardar uma cópia do código mais velha que a que a BOOT gravou, e só o
/// `fence.i` a faz enxergá-la. A cache só de dados não conta.
List<String> fetchSources(Map<dynamic, dynamic> document) {
  final instructions = memoriesOf(document, 'instructions');
  final data = memoriesOf(document, 'data');
  return [
    if (instructions.any((m) => m['cache'] != null)) 'a cache de instruções',
    if (instructions.any((m) => m['on_bus'] == true))
      'a memória de instruções no barramento',
    if (data.any((m) => m['fetch'] == true))
      'uma RAM que a busca de instruções alcança',
  ];
}

/// Se o documento tem um CLINT ou um PLIC: os dois são ligados direto nas
/// interrupções do núcleo, que então precisa do `Interrupts`.
bool takesInterrupts(Map<dynamic, dynamic> document) {
  final peripherals = document['peripherals'];
  return peripherals is Map &&
      (peripherals.containsKey('CLINT') || peripherals.containsKey('PLIC'));
}

/// As extensões obrigatórias do documento, cada uma com o motivo.
Map<String, String> requiredExtensions(Map<dynamic, dynamic> document) {
  final sources = fetchSources(document);
  final core = document['core'];
  final listed = core is Map
      ? [
          for (final e in core['extensions'] as List? ?? const [])
            '$e'.toLowerCase(),
        ]
      : const <String>[];
  // O CLINT e o PLIC travam o que o app ligou por eles; um projeto que já os
  // tinha sem o Interrupts não é mexido.
  final locked = takesInterrupts(document) && listed.contains('interrupts');
  return {
    if (hasNarrowAddress(document))
      'AccessFaults': 'o barramento de endereços (addr_t) menor que o XLEN'
    else if (locked && listed.contains('accessfaults'))
      'AccessFaults': 'as interrupções do CLINT ou do PLIC',
    if (locked) 'Interrupts': 'o CLINT ou o PLIC está no mapa',
    if (sources.isNotEmpty) 'Zifencei': sources.join(', '),
  };
}

const _interruptsKey = 'takesInterrupts';

/// Acompanha o CLINT e o PLIC: quando um deles entra no mapa, o app liga
/// o `Zicsr`, o `Interrupts`, o `AccessFaults` e, com o `Zihpm`, o `Sscofpmf`; quando
/// os dois saem, desliga as de interrupção. Só age na virada, para não mexer num
/// projeto que já estava assim.
List<Forced> _followInterrupts(PendingDocument pending) {
  final core = pending.current['core'];
  if (core is! Map) return const [];
  final was =
      pending.remembered[_interruptsKey] as bool? ??
      takesInterrupts({
        'core': pending.savedAt(['core']),
        'peripherals': pending.savedAt(['peripherals']),
      });
  final now = takesInterrupts(pending.current);
  pending.remembered[_interruptsKey] = now;
  if (was == now) return const [];
  final listed = [
    for (final e in core['extensions'] as List? ?? const []) '$e',
  ];
  final lower = {for (final e in listed) e.toLowerCase()};
  if (!now) {
    final gone = [
      for (final e in listed)
        if (const {'interrupts', 'sscofpmf'}.contains(e.toLowerCase())) e,
    ];
    if (gone.isEmpty) return const [];
    pending.set(
      ['core', 'extensions'],
      [
        for (final e in listed)
          if (!gone.contains(e)) e,
      ],
    );
    return [
      for (final e in gone)
        Forced(e, 'o CLINT e o PLIC saíram do mapa', on: false),
    ];
  }
  final forced = [
    if (!_hasCsr(lower)) const Forced('Zicsr', 'as interrupções precisam dele'),
    if (!lower.contains('interrupts'))
      const Forced(
        'Interrupts',
        'o CLINT ou o PLIC entrou no mapa e eles exigem interrupções no núcleo',
      ),
    if (!lower.contains('accessfaults'))
      const Forced('AccessFaults', 'as interrupções precisam dela'),
    if (lower.contains('zihpm') && !lower.contains('sscofpmf'))
      const Forced('Sscofpmf', 'o Zihpm com as interrupções ligadas'),
  ];
  if (forced.isNotEmpty) {
    pending.set(
      ['core', 'extensions'],
      [...listed, for (final f in forced) f.extension],
    );
  }
  return forced;
}

/// Põe em `core.extensions` o que o documento obriga e ainda falta, e o que
/// essas extensões exigem (o AccessFaults pede o Zicsr). O que deixou de ser
/// obrigatório só fica solto na página do Core; só o CLINT que sai leva as
/// extensões de interrupção. Devolve o que mudou, com o motivo de cada uma,
/// para a página avisar a pessoa.
List<Forced> syncRequiredExtensions(PendingDocument pending) {
  if (pending.current['core'] is! Map) return const [];
  final forced = _followInterrupts(pending);
  final required = requiredExtensions(pending.current);
  if (required.isEmpty) return forced;
  // O set pode ter refeito o documento, então o núcleo é lido de novo.
  final core = pending.current['core'] as Map;
  final listed = [
    for (final e in core['extensions'] as List? ?? const []) '$e',
  ];
  final lower = {for (final e in listed) e.toLowerCase()};
  final reasons = {
    if (required.containsKey('AccessFaults'))
      'Zicsr': 'o AccessFaults precisa dele',
    ...required,
  };
  final missing = [
    for (final e in reasons.entries)
      if (!lower.contains(e.key.toLowerCase()) &&
          !(e.key == 'Zicsr' && _hasCsr(lower)))
        Forced(e.key, e.value),
  ];
  if (missing.isEmpty) return forced;
  pending.set(
    ['core', 'extensions'],
    [...listed, for (final f in missing) f.extension],
  );
  return [...forced, ...missing];
}

/// Se a lista (em minúsculas) já traz os registradores de controle: o Zicntr e
/// o Zihpm incluem o Zicsr.
bool _hasCsr(Set<String> lower) =>
    lower.any(const {'zicsr', 'zicntr', 'zihpm'}.contains);
