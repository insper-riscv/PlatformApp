import 'package:material_ui/material_ui.dart';

import '../memory_model.dart';
import '../peripherals.dart';
import '../tools.dart';

/// O nome de um tipo de memória num lado: a mesma memória emulada é uma
/// FLASH nas instruções e uma RAM nos dados.
String typeLabel(String type, {required bool instructions}) => switch (type) {
      'onchip' => 'Blocos do FPGA',
      'emulated' => instructions ? 'FLASH emulada' : 'RAM emulada',
      'flash' => 'FLASH (chip)',
      'sdram' => 'SDRAM',
      'sram' => 'SRAM',
      _ => type,
    };

/// O que o tipo é, em uma linha (o texto de ajuda do campo Tipo).
String typeHelp(String type, {required bool instructions}) => switch (type) {
      'onchip' => 'Memória dentro do FPGA.',
      'emulated' => 'Blocos do FPGA com a latência de ${instructions ? 'uma FLASH' : 'uma RAM'}.',
      'flash' => 'Chip de FLASH da placa.',
      'sdram' => 'SDRAM da placa.',
      'sram' => 'SRAM da placa.',
      _ => '',
    };

/// Os tipos que um segmento externo pode ter naquela placa e naquele lado.
/// Blocos do FPGA e a memória emulada existem em toda placa; SDRAM, SRAM e
/// FLASH só se a placa tem o chip (`memories` do `board.yaml`), e a FLASH só
/// serve para instruções. Sem a placa, vale tudo o que o lado aceita.
List<String> allowedTypes(BoardInfo? board, {required bool instructions}) {
  final m = board?.memories;
  final out = ['onchip', 'emulated'];
  final hasFlash = m == null || m.contains('nor') || m.contains('serial_flash') || m.contains('onchip_flash');
  if (instructions && hasFlash) out.add('flash');
  if (m == null || m.contains('sdram')) out.add('sdram');
  if (m == null || m.contains('sram')) out.add('sram');
  return out;
}

/// O tipo de um segmento externo novo: o chip da placa se há, senão a emulada.
String _newExternalType(List<String> allowed, {required bool instructions}) {
  for (final t in instructions ? ['flash', 'sdram', 'sram', 'emulated'] : ['sdram', 'sram', 'emulated']) {
    if (allowed.contains(t)) return t;
  }
  return 'onchip';
}

/// Editor da memória de instruções e da de dados: cada lado tem quantos
/// segmentos externos se queira, mas no máximo uma memória interna (a porta
/// direta da CPU) e uma cache. Cada segmento tem tipo, endereço, tamanho e,
/// se externo, cache. Os tipos oferecidos são os da [board]. Muda o [draft]
/// no lugar e avisa por [onChanged].
class MemoryLayoutEditor extends StatelessWidget {
  const MemoryLayoutEditor({super.key, required this.draft, required this.onChanged, this.board});

  final MemoryDraft draft;
  final VoidCallback onChanged;
  final BoardInfo? board;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _side(context, 'Memória de Instruções', draft.instructions, instructions: true),
      const SizedBox(height: 20),
      _side(context, 'Memória de Dados', draft.data, instructions: false),
    ]);
  }

  Widget _side(BuildContext context, String title, List<SegmentDraft> list, {required bool instructions}) {
    final theme = Theme.of(context);
    final types = allowedTypes(board, instructions: instructions);
    final hasInternal = list.any((s) => !s.onBus);
    final hasExternal = list.any((s) => s.onBus);
    // A cache é do lado, uma só: o valor de antes da mudança, para recolocá-la
    // depois (ela fica no primeiro segmento externo).
    final cache = sideCache(list);
    final overlap = draft.overlapFix();
    void changed() {
      setSideCache(list, cache);
      onChanged();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: theme.textTheme.titleSmall),
      // A cache só existe sobre memória externa (no barramento).
      if (hasExternal)
        Row(children: [
          Text('Cache', style: theme.textTheme.bodyMedium),
          const SizedBox(width: 8),
          Switch(
            value: cache != null,
            onChanged: (v) {
              setSideCache(list, v ? MemoryModel.defaultCacheBits : null);
              onChanged();
            },
          ),
          const SizedBox(width: 12),
          if (cache != null)
            SizedBox(
              width: 210,
              child: SyncField(
                label: 'Tamanho em bits (aceita K)',
                value: '$cache',
                onChanged: (v) {
                  setSideCache(list, parseCacheBits(v) ?? 0);
                  onChanged();
                },
              ),
            ),
        ])
      else
        const SizedBox(height: 8),
      for (var i = 0; i < list.length; i++)
        _SegmentCard(
          key: ObjectKey(list[i]),
          segment: list[i],
          label: list.length > 1 ? '$title ${i + 1}' : title,
          instructions: instructions,
          types: types,
          // Só uma interna por lado: a que já existe é a única que fica interna.
          canBeInternal: !hasInternal || !list[i].onBus,
          canRemove: list.length > 1,
          fixBase: overlap != null && identical(overlap.segment, list[i]) ? overlap.base : null,
          onRemove: () {
            list.removeAt(i);
            changed();
          },
          onChanged: changed,
        ),
      // O Tools aceita um segmento por lado: só se oferece o que falta.
      if (list.length > 1)
        Text(
          'O Tools aceita um segmento por lado: remova os que sobram.',
          style: TextStyle(color: theme.colorScheme.error),
        ),
      if (list.isEmpty) Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () {
            final size = instructions ? '64K' : '1M';
            final bytes = evalBytes(size)!;
            list.add(SegmentDraft(
              type: _newExternalType(types, instructions: instructions),
              onBus: true,
              base: draft.nextFreeBase(bytes),
              size: size,
            ));
            changed();
          },
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Adicionar memória externa'),
        ),
      ),
    ]);
  }
}

/// O tamanho da cache de um lado, ou null se não há (é uma por lado).
int? sideCache(List<SegmentDraft> list) => list.map((s) => s.cacheBits).whereType<int>().firstOrNull;

/// Liga ([bits] dado) ou desliga ([bits] nulo) a cache de um lado. Ela fica no
/// primeiro segmento externo e, sem nenhum externo, não existe.
void setSideCache(List<SegmentDraft> list, int? bits) {
  for (final s in list) {
    s.cacheBits = null;
  }
  if (bits == null) return;
  for (final s in list) {
    if (s.onBus) {
      s.cacheBits = bits;
      return;
    }
  }
}

class _SegmentCard extends StatelessWidget {
  const _SegmentCard({
    super.key,
    required this.segment,
    required this.label,
    required this.instructions,
    required this.types,
    required this.canBeInternal,
    required this.canRemove,
    this.fixBase,
    required this.onRemove,
    required this.onChanged,
  });

  /// Endereço livre sugerido quando este segmento colide com outro.
  final int? fixBase;

  final SegmentDraft segment;
  final String label;
  final bool instructions;
  final List<String> types;
  final bool canBeInternal;
  final bool canRemove;
  final VoidCallback onRemove;
  final VoidCallback onChanged;

  void _set(void Function() change) {
    change();
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = segment;
    // O tipo atual sempre aparece, mesmo que a placa não o tenha (um molde antigo).
    final options = types.contains(s.type) ? types : [...types, s.type];
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    enabled: canBeInternal,
                    label: const Text('Interna (Core)'),
                    icon: const Icon(Icons.memory, size: 18),
                  ),
                  const ButtonSegment(
                    value: true,
                    label: Text('Externa (barramento)'),
                    icon: Icon(Icons.cable, size: 18),
                  ),
                ],
                selected: {s.onBus},
                onSelectionChanged: (v) => _set(() {
                  s.onBus = v.first;
                  if (!s.onBus) {
                    // A memória interna é só blocos do FPGA e não tem cache.
                    s.type = 'onchip';
                    s.cacheBits = null;
                  }
                }),
              ),
            ),
            if (canRemove)
              IconButton(tooltip: 'Remover este segmento', icon: const Icon(Icons.delete_outline), onPressed: onRemove),
          ]),
          if (!canBeInternal && s.onBus)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Já há uma memória interna neste lado: só pode haver uma.', style: theme.textTheme.bodySmall),
            ),
          const SizedBox(height: 12),
          Wrap(spacing: 12, runSpacing: 12, children: [
            SizedBox(
              width: 230,
              child: DropdownButtonFormField<String>(
                initialValue: options.contains(s.type) ? s.type : null,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'Tipo',
                  isDense: true,
                  helperText: typeHelp(s.type, instructions: instructions),
                  helperMaxLines: 2,
                ),
                items: [
                  for (final t in options)
                    DropdownMenuItem(value: t, child: Text(typeLabel(t, instructions: instructions))),
                ],
                // Interna é sempre blocos do FPGA; só a externa escolhe o tipo.
                onChanged: !s.onBus
                    ? null
                    : (v) => _set(() {
                          s.type = v ?? s.type;
                          if (s.type == 'emulated') {
                            s.latencyFirst ??= 24;
                            s.latencyNext ??= 4;
                            // O setor de apagamento é da FLASH emulada, não da RAM.
                            s.sectorBytes = instructions ? (s.sectorBytes ?? 4096) : null;
                          }
                        }),
              ),
            ),
            SizedBox(
              width: 210,
              child: SyncField(
                label: 'Endereço inicial (base)',
                helper: s.base == null || evalBytes(s.size) == null
                    ? null
                    : 'Termina em ${hex(s.base! + evalBytes(s.size)! - 1)}',
                value: s.base == null ? '' : hex(s.base!),
                error: fixBase == null ? null : 'Colide com outra memória',
                suffix: fixBase == null
                    ? null
                    : IconButton(
                        tooltip: 'Usar 0x${fixBase!.toRadixString(16).toUpperCase()} (logo depois das outras memórias)',
                        icon: const Icon(Icons.auto_fix_high),
                        onPressed: () => _set(() => s.base = fixBase),
                      ),
                onChanged: (v) => _set(() => s.base = parseAddress(v)),
              ),
            ),
            SizedBox(
              width: 130,
              child: SyncField(label: 'Tamanho', value: s.size, onChanged: (v) => _set(() => s.size = v.trim())),
            ),
          ]),
          if (s.type == 'emulated') ...[
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              SizedBox(
                width: 170,
                child: SyncField(
                  label: 'Latência do 1º acesso',
                  value: '${s.latencyFirst ?? ''}',
                  onChanged: (v) => _set(() => s.latencyFirst = int.tryParse(v.trim())),
                ),
              ),
              SizedBox(
                width: 170,
                child: SyncField(
                  label: 'Latência dos seguintes',
                  value: '${s.latencyNext ?? ''}',
                  onChanged: (v) => _set(() => s.latencyNext = int.tryParse(v.trim())),
                ),
              ),
              if (instructions)
                SizedBox(
                  width: 150,
                  child: SyncField(
                    label: 'Setor (bytes)',
                    value: '${s.sectorBytes ?? ''}',
                    onChanged: (v) => _set(() => s.sectorBytes = int.tryParse(v.trim())),
                  ),
                ),
            ]),
          ],
        ]),
      ),
    );
  }
}

/// Campo de texto que acompanha o valor do rascunho: edita o texto sem
/// perder o cursor, e mostra o valor novo se o rascunho muda por fora (por
/// exemplo quando a memória de inicialização move o segmento).
class SyncField extends StatefulWidget {
  const SyncField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.helper,
    this.error,
    this.suffix,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;

  /// Texto de ajuda sob o campo (por exemplo onde o segmento termina).
  final String? helper;

  /// Mensagem de erro sob o campo, se o valor digitado não vale.
  final String? error;

  /// Botão dentro do campo, à direita (por exemplo "usar o endereço sugerido").
  final Widget? suffix;

  @override
  State<SyncField> createState() => _SyncFieldState();
}

class _SyncFieldState extends State<SyncField> {
  late final _controller = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(SyncField old) {
    super.didUpdateWidget(old);
    // Só troca o texto se o valor do rascunho de fato difere do que está digitado.
    if (widget.value != old.value && widget.value != _controller.text.trim()) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _controller,
        decoration: InputDecoration(
          labelText: widget.label,
          isDense: true,
          helperText: widget.helper,
          errorText: widget.error,
          errorMaxLines: 3,
          suffixIcon: widget.suffix,
        ),
        onChanged: widget.onChanged,
      );
}
