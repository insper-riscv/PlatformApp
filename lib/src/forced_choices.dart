/// O que uma escolha obriga o app a mudar em outra parte do projeto.
///
/// Ligar o `M` leva o `Zmmul` embora, um `addr_t` estreito liga o
/// `AccessFaults`, um CLINT liga o `Interrupts`. Cada mudança dessas vira um
/// [Forced], e o app a mostra num pop-up em vez de deixá-la passar em silêncio.
library;

/// Uma extensão que o app ligou ou desligou por causa de outra escolha.
class Forced {
  const Forced(this.extension, this.reason, {this.on = true});

  /// A extensão que mudou.
  final String extension;

  /// O que a obrigou, em uma frase que completa "porque ...".
  final String reason;

  /// Se foi ligada (true) ou desligada (false).
  final bool on;

  @override
  String toString() => '${on ? '+' : '-'}$extension ($reason)';
}

/// O que cada extra liga junto. O Tools confere de novo ao gerar.
const extensionNeeds = {
  'Interrupts': ['Zicsr'],
  'AccessFaults': ['Zicsr'],
  'Sscofpmf': ['Zihpm', 'Interrupts'],
  'U': ['Zicsr'],
  'Smrnmi': ['Zicsr'],
  'Sdext': ['Zicsr'],
  'Sdtrig': ['Zicsr'],
};

/// As mudanças de [before] para [after] no núcleo, além de [clicked], a que a
/// pessoa escolheu: o que foi ligado por ela precisar, o que saiu porque a
/// escolhida já o inclui ou não convive com ele.
List<Forced> explainToggle({
  required String clicked,
  required Set<String> before,
  required Set<String> after,
  required Set<String> impliedByClicked,
  required Set<String> excludedByClicked,
  required bool on,
}) {
  final out = <Forced>[];
  for (final e in after.difference(before)) {
    if (e == clicked) continue;
    out.add(Forced(e, 'o $clicked precisa dela'));
  }
  for (final e in before.difference(after)) {
    if (e == clicked) continue;
    if (!on) {
      out.add(Forced(e, 'depende do $clicked', on: false));
    } else if (impliedByClicked.contains(e)) {
      out.add(Forced(e, 'o $clicked a inclui'));
    } else if (excludedByClicked.contains(e)) {
      out.add(Forced(e, 'não pode ficar junto do $clicked', on: false));
    } else {
      out.add(Forced(e, 'o $clicked a substitui', on: false));
    }
  }
  return out;
}
