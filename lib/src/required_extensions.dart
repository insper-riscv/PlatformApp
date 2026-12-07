/// As extensões que o resto da plataforma obriga o núcleo a ter.
///
/// O Tools recusa (`platform check`) uma plataforma que precisa de uma
/// extensão e não a tem. O app liga a extensão sozinho, como faz o Zmmul com o
/// M, e a deixa travada na página do Core enquanto a precisão durar.
library;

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

/// As extensões obrigatórias do documento, cada uma com o motivo.
Map<String, String> requiredExtensions(Map<dynamic, dynamic> document) {
  final sources = fetchSources(document);
  return {
    if (hasNarrowAddress(document))
      'AccessFaults': 'o barramento de endereços (addr_t) menor que o XLEN',
    if (sources.isNotEmpty) 'Zifencei': sources.join(', '),
  };
}

/// Põe em `core.extensions` o que o documento obriga e ainda falta, e o que
/// essas extensões exigem (o AccessFaults pede o Zicsr). Nada é desligado: o
/// que deixou de ser obrigatório só fica solto na página do Core.
void syncRequiredExtensions(PendingDocument pending) {
  final core = pending.current['core'];
  if (core is! Map) return;
  final required = requiredExtensions(pending.current);
  if (required.isEmpty) return;
  final listed = [
    for (final e in core['extensions'] as List? ?? const []) '$e',
  ];
  final lower = {for (final e in listed) e.toLowerCase()};
  final missing = [
    for (final e in [
      if (required.containsKey('AccessFaults')) 'Zicsr',
      ...required.keys,
    ])
      if (!lower.contains(e.toLowerCase())) e,
  ];
  if (missing.isEmpty) return;
  pending.set(['core', 'extensions'], [...listed, ...missing]);
}
