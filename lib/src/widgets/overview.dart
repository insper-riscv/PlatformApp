/// A aba Visão geral do editor: um painel do projeto com o cabeçalho, o
/// núcleo, o mapa de memória, as janelas dos periféricos e a placa.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../memory_types.dart';
import '../overview_map.dart';
import '../tools/envelope.dart';
import '../tools/models.dart';
import 'board_tags.dart';
import 'columns.dart';
import 'core_picker.dart' show hasNarrowAddress;
import 'migration.dart';

/// Os nomes do alvo do projeto.
String targetName(String target) => switch (target) {
  'fpga' => 'Placa FPGA',
  'simulation' => 'Simulação',
  'asic' => 'ASIC',
  _ => target,
};

/// O resultado do último Conferir, para o cabeçalho.
class CheckSummary {
  const CheckSummary({
    required this.passed,
    this.errors = 0,
    this.warnings = 0,
    this.firstPath,
    this.stale = false,
  });

  /// Resume os [problems] que o Conferir achou; [passed] é o veredito dele.
  factory CheckSummary.of(List<Problem> problems, {required bool passed}) {
    final errors = problems.where((p) => p.isError).length;
    return CheckSummary(
      passed: passed && errors == 0,
      errors: errors,
      warnings: problems.where((p) => p.severity == 'warning').length,
      firstPath: problems
          .where((p) => p.isError && (p.path?.isNotEmpty ?? false))
          .firstOrNull
          ?.path,
    );
  }

  final bool passed;
  final int errors;
  final int warnings;

  /// O caminho, no documento, do primeiro erro que tem um.
  final List<Object?>? firstPath;

  /// O documento mudou depois do Conferir.
  final bool stale;

  CheckSummary get asStale => CheckSummary(
    passed: passed,
    errors: errors,
    warnings: warnings,
    firstPath: firstPath,
    stale: true,
  );

  String get text {
    final base = passed
        ? (warnings == 0
              ? 'Passou na conferência'
              : 'Passou com ${_count(warnings, 'aviso')}')
        : (errors == 0
              ? 'Não passou'
              : 'Não passou: ${_count(errors, 'erro')}');
    return stale ? '$base (antes das últimas alterações)' : base;
  }

  static String _count(int n, String word) => '$n $word${n == 1 ? '' : 's'}';
}

/// A aba do editor onde se trata o erro que está em [path].
MigrationTab? tabForPath(List<Object?>? path) {
  if (path == null || path.isEmpty) return null;
  return switch ('${path.first}') {
    'core' => MigrationTab.core,
    'memory' || 'boot' || 'instr_banks' || 'reserved' => MigrationTab.memory,
    'peripherals' || 'console' => MigrationTab.peripherals,
    _ => MigrationTab.others,
  };
}

/// A cor de cada tipo de bloco do mapa, nos dois temas.
({Color accent, Color fill}) _tone(BuildContext context, MapKind kind) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final accent = switch (kind) {
    MapKind.boot => dark ? const Color(0xFFE0A93B) : const Color(0xFFB87708),
    MapKind.instructions =>
      dark ? const Color(0xFF6DB0EA) : const Color(0xFF1F6DB2),
    MapKind.data => dark ? const Color(0xFF3ACC9F) : const Color(0xFF12805F),
  };
  return (accent: accent, fill: accent.withValues(alpha: dark ? 0.2 : 0.12));
}

const _mono = TextStyle(fontFamily: 'monospace', fontSize: 12);

/// Um painel da tela: título, ícone e o conteúdo.
class OverviewPanel extends StatelessWidget {
  const OverviewPanel({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final IconData icon;
  final String? subtitle;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    icon,
                    size: 20,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(title, style: theme.textTheme.titleMedium),
                    ),
                  ),
                  ?trailing,
                ],
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

// ---- cabeçalho ----------------------------------------------------------

class OverviewHeader extends StatelessWidget {
  const OverviewHeader({
    super.key,
    required this.projectName,
    required this.target,
    required this.boardTitle,
    required this.platformPath,
    required this.dirty,
    required this.check,
    required this.busy,
    required this.onCheck,
    required this.onOpenTab,
  });

  final String projectName;
  final String target;
  final String? boardTitle;
  final String platformPath;
  final bool dirty;
  final CheckSummary? check;
  final bool busy;
  final VoidCallback onCheck;
  final void Function(MigrationTab tab) onOpenTab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final summary = check;
    final goTab = tabForPath(summary?.firstPath);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(projectName, style: theme.textTheme.headlineSmall),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Chip(
                    key: const ValueKey('overview-target'),
                    avatar: const Icon(Icons.layers_outlined, size: 18),
                    label: Text(targetName(target)),
                  ),
                  if (boardTitle != null)
                    Chip(
                      key: const ValueKey('overview-board'),
                      avatar: Icon(
                        Icons.developer_board,
                        size: 18,
                        color: scheme.onPrimaryContainer,
                      ),
                      backgroundColor: scheme.primaryContainer,
                      side: BorderSide.none,
                      label: Text(
                        boardTitle!,
                        style: TextStyle(
                          color: scheme.onPrimaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  Chip(
                    key: const ValueKey('overview-saved'),
                    avatar: Icon(
                      dirty ? Icons.edit_outlined : Icons.check_circle_outline,
                      size: 18,
                    ),
                    label: Text(
                      dirty ? 'Alterações não salvas' : 'Arquivo salvo',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Flexible(child: SelectableText(platformPath, style: _mono)),
                  IconButton(
                    key: const ValueKey('overview-copy-path'),
                    tooltip: 'Copiar o caminho do platform.yaml',
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: platformPath),
                      );
                      if (!context.mounted) return;
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(content: Text('Caminho copiado')),
                      );
                    },
                    icon: const Icon(Icons.copy),
                  ),
                ],
              ),
              const Divider(height: 24),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (summary == null)
                    Text('Ainda não conferida nesta sessão.', style: muted)
                  else
                    Semantics(
                      container: true,
                      liveRegion: true,
                      label: 'Último Conferir: ${summary.text}',
                      child: ExcludeSemantics(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              summary.passed
                                  ? (summary.warnings == 0
                                        ? Icons.check_circle
                                        : Icons.warning_amber)
                                  : Icons.error,
                              size: 20,
                              color: summary.passed
                                  ? (summary.warnings == 0
                                        ? scheme.tertiary
                                        : scheme.secondary)
                                  : scheme.error,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              key: const ValueKey('overview-check-result'),
                              summary.text,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (!(summary?.passed ?? true) && goTab != null)
                    TextButton(
                      style: _quiet(context),
                      key: const ValueKey('overview-check-go'),
                      onPressed: () => onOpenTab(goTab),
                      child: Text('Ir para ${goTab.label}'),
                    ),
                  OutlinedButton.icon(
                    style: _quiet(context),
                    key: const ValueKey('overview-check'),
                    onPressed: busy ? null : onCheck,
                    icon: const Icon(Icons.rule, size: 18),
                    label: const Text('Conferir agora'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- núcleo -------------------------------------------------------------

class CoreOverview extends StatelessWidget {
  const CoreOverview({
    super.key,
    required this.core,
    required this.profile,
    required this.profiles,
    required this.narrowAddress,
    required this.onEdit,
  });

  /// O bloco `core` do documento.
  final Object? core;
  final String? profile;
  final ProfilesInfo? profiles;
  final bool narrowAddress;
  final VoidCallback onEdit;

  Widget _chip(
    BuildContext context,
    String label, {
    required bool on,
    String? tip,
    bool locked = false,
    Key? key,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tip ?? label,
      child: Chip(
        key: key,
        visualDensity: VisualDensity.compact,
        avatar: on
            ? Icon(
                locked ? Icons.lock_outline : Icons.check,
                size: 16,
                color: scheme.onPrimaryContainer,
              )
            : null,
        backgroundColor: on ? scheme.primaryContainer : null,
        side: on ? BorderSide.none : BorderSide(color: scheme.outline),
        label: Text(
          label,
          style: TextStyle(
            color: on ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
            fontWeight: on ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final map = core is Map ? core as Map : const <dynamic, dynamic>{};
    final base =
        'rv${map['type'] ?? 32}${'${map['base'] ?? 'I'}'.toLowerCase()}';
    final listed = [
      if (map['extensions'] is List)
        for (final e in map['extensions'] as List) '$e',
    ];
    final lower = {for (final e in listed) e.toLowerCase()};
    final bases = {
      ...?profiles?.bases,
      if (profiles != null) ...['rv64i', 'rv64e'],
      base,
    };
    final implies = profiles?.implies ?? const <String, List<String>>{};
    String? includedBy(String name) {
      final by = [
        for (final e in listed)
          if (implies[e]?.contains(name) ?? false) e,
        if (narrowAddress && name == 'AccessFaults')
          'o endereço (addr_t) menor que o XLEN',
      ];
      return by.isEmpty ? null : by.join(', ');
    }

    final offered = {
      for (final e in [
        ...?profiles?.extensions.map((e) => e.name),
        ...?profiles?.extras,
      ])
        e,
    };
    final off = [
      for (final e in offered)
        if (!lower.contains(e.toLowerCase()) &&
            !(narrowAddress && e == 'AccessFaults'))
          e,
    ];
    final on = [
      ...listed,
      if (narrowAddress && !lower.contains('accessfaults')) 'AccessFaults',
    ];
    return OverviewPanel(
      key: const ValueKey('overview-core'),
      title: 'Núcleo',
      icon: Icons.memory,
      trailing: TextButton(
        style: _quiet(context),
        key: const ValueKey('overview-core-edit'),
        onPressed: onEdit,
        child: const Text('Editar'),
      ),
      children: [
        Text('Base', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final b in bases)
              _chip(
                context,
                b.toUpperCase(),
                on: b == base,
                key: ValueKey('overview-base-$b'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text('Extensões ligadas', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        if (on.isEmpty)
          Text('Nenhuma extensão.', style: theme.textTheme.bodySmall)
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in on)
                _chip(
                  context,
                  e,
                  on: true,
                  locked: includedBy(e) != null,
                  tip: includedBy(e) == null
                      ? e
                      : '$e: obrigatória, já incluída por ${includedBy(e)}',
                  key: ValueKey('overview-ext-$e'),
                ),
            ],
          ),
        if (off.isNotEmpty)
          Theme(
            data: theme.copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const ValueKey('overview-ext-off'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              title: Text('Disponíveis e desligadas (${off.length})'),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final e in off) _chip(context, e, on: false),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (profile != null) ...[
          const SizedBox(height: 8),
          Text('Perfil formado', style: theme.textTheme.labelLarge),
          SelectableText(
            profile!,
            key: const ValueKey('overview-profile'),
            style: _mono.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

// ---- mapa de memória ----------------------------------------------------

const _addressWidth = 112.0;

class MemoryMapPanel extends StatelessWidget {
  const MemoryMapPanel({super.key, required this.rows, required this.onEdit});

  final List<MapRow> rows;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget legend(MapKind kind, String text) {
      final tone = _tone(context, kind);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: tone.accent,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 6),
          Text(text, style: theme.textTheme.bodySmall),
        ],
      );
    }

    return OverviewPanel(
      key: const ValueKey('overview-map'),
      title: 'Mapa de memória',
      icon: Icons.view_agenda_outlined,
      subtitle:
          'Do arquivo salvo, do menor ao maior endereço. A altura de cada '
          'bloco só indica a ordem de grandeza, não é a escala.',
      trailing: TextButton(
        style: _quiet(context),
        key: const ValueKey('overview-map-edit'),
        onPressed: onEdit,
        child: const Text('Editar'),
      ),
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            legend(MapKind.boot, 'Boot'),
            legend(MapKind.instructions, 'Memória de instruções'),
            legend(MapKind.data, 'Memória de dados'),
          ],
        ),
        const SizedBox(height: 12),
        if (rows.isEmpty)
          const Text('A plataforma não declara memórias.')
        else
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: switch (row) {
                MapBlock() => _BlockRow(block: row),
                MapGap() => _GapRow(gap: row),
              },
            ),
      ],
    );
  }
}

class _BlockRow extends StatelessWidget {
  const _BlockRow({required this.block});

  final MapBlock block;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = _tone(context, block.kind);
    final muted = theme.colorScheme.onSurfaceVariant;
    final base = block.base == null ? '?' : addressText(block.base!);
    final last = block.last == null ? '?' : addressText(block.last!);
    final size = block.sizeBytes == null ? '?' : humanBytes(block.sizeBytes!);
    return MergeSemantics(
      child: Semantics(
        container: true,
        label:
            '${block.title}, ${block.subtitle}, de $base a $last, $size. '
            '${block.facts.map((f) => f.label).join(', ')}',
        child: IntrinsicHeight(
          key: ValueKey('map-${block.title}'),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: _addressWidth,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(base, style: _mono.copyWith(color: muted)),
                    Text(last, style: _mono.copyWith(color: muted)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    constraints: BoxConstraints(minHeight: block.height),
                    color: tone.fill,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(width: 5, color: tone.accent),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        block.title,
                                        style: theme.textTheme.titleSmall,
                                      ),
                                    ),
                                    Text(
                                      size,
                                      style: theme.textTheme.titleSmall,
                                    ),
                                  ],
                                ),
                                if (block.subtitle.isNotEmpty)
                                  Text(
                                    block.subtitle,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: muted,
                                    ),
                                  ),
                                if (block.facts.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      for (final f in block.facts)
                                        _FactTag(fact: f),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FactTag extends StatelessWidget {
  const _FactTag({required this.fact});

  final MapFact fact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tag = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outline),
        borderRadius: BorderRadius.circular(12),
        color: theme.colorScheme.surface.withValues(alpha: 0.6),
      ),
      child: Text(fact.label, style: theme.textTheme.bodySmall),
    );
    return fact.detail == null
        ? tag
        : Tooltip(message: fact.detail!, child: tag);
  }
}

class _GapRow extends StatelessWidget {
  const _GapRow({required this.gap});

  final MapGap gap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final size = humanBytes(gap.sizeBytes);
    final range = rangeText(gap.base, gap.last);
    final text = gap.hole
        ? 'Buraco de $size: lê zero e descarta escritas ($range)'
        : 'Sem memória ligada: $size ($range)';
    return Semantics(
      container: true,
      label: text,
      child: ExcludeSemantics(
        child: Row(
          key: ValueKey('gap-${gap.base}'),
          children: [
            const SizedBox(width: _addressWidth + 10),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: theme.colorScheme.outline,
                    style: gap.hole ? BorderStyle.solid : BorderStyle.none,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      gap.hole ? Icons.block : Icons.more_vert,
                      size: 16,
                      color: muted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        text,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---- periféricos --------------------------------------------------------

class PeripheralWindows extends StatelessWidget {
  const PeripheralWindows({
    super.key,
    required this.regions,
    required this.onEdit,
  });

  final List<Region> regions;
  final VoidCallback onEdit;

  Widget _row(BuildContext context, Region r) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final base = parseAddress(r.base);
    return MergeSemantics(
      child: Padding(
        key: ValueKey('window-${r.name}-${r.base}'),
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Text.rich(
                TextSpan(
                  text: r.name,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  children: [
                    if (r.kind != null)
                      TextSpan(
                        text: '  ${r.kind}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Text(
              base == null ? r.base : addressText(base),
              style: _mono.copyWith(color: muted),
            ),
            SizedBox(
              width: 72,
              child: Text(
                humanBytes(r.sizeBytes),
                textAlign: TextAlign.end,
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sorted = windowsByAddress(regions);
    final system = [
      for (final r in sorted)
        if (isSystemWindow(r)) r,
    ];
    final others = [
      for (final r in sorted)
        if (!isSystemWindow(r)) r,
    ];
    Widget group(String title, List<Region> list) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2),
          child: Text(title, style: theme.textTheme.labelLarge),
        ),
        for (final (i, r) in list.indexed) ...[
          if (i > 0) const Divider(height: 1),
          _row(context, r),
        ],
      ],
    );
    return OverviewPanel(
      key: const ValueKey('overview-windows'),
      title: 'Janelas de periféricos',
      icon: Icons.settings_input_component,
      subtitle: 'Endereço de início e tamanho de cada janela.',
      trailing: TextButton(
        style: _quiet(context),
        key: const ValueKey('overview-windows-edit'),
        onPressed: onEdit,
        child: const Text('Editar'),
      ),
      children: [
        if (sorted.isEmpty) const Text('Nenhum periférico resolvido.'),
        if (others.isNotEmpty) group('Periféricos', others),
        if (system.isNotEmpty) ...[
          const SizedBox(height: 8),
          group(
            'Controladores do sistema (${system.map((r) => r.name).join(' e ')})',
            system,
          ),
        ],
      ],
    );
  }
}

// ---- placa --------------------------------------------------------------

class BoardOverview extends StatelessWidget {
  const BoardOverview({super.key, required this.board});

  final BoardInfo board;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OverviewPanel(
          key: const ValueKey('overview-board-panel'),
          title: 'Recursos da placa',
          icon: Icons.developer_board,
          subtitle: '${board.family} · ${board.device}',
          children: [BoardTags(board: board)],
        ),
        if (board.notes.isNotEmpty)
          _Collapsible(
            key: const ValueKey('overview-notes'),
            title: 'Notas da placa (${board.notes.length})',
            icon: Icons.sticky_note_2_outlined,
            children: [
              for (final note in board.notes)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(right: 8),
                        child: Text('•'),
                      ),
                      Expanded(
                        child: SelectableText(
                          note,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        if (board.pins.isNotEmpty) PinsPanel(pins: board.pins),
      ],
    );
  }
}

/// Um painel recolhido por padrão.
class _Collapsible extends StatelessWidget {
  const _Collapsible({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: theme.copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            leading: Icon(icon, size: 20),
            title: Text(title, style: theme.textTheme.titleMedium),
            subtitle: subtitle == null ? null : Text(subtitle!),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// Os pinos da placa, só para ler, com busca.
class PinsPanel extends StatefulWidget {
  const PinsPanel({super.key, required this.pins});

  final List<PinInfo> pins;

  @override
  State<PinsPanel> createState() => _PinsPanelState();
}

class _PinsPanelState extends State<PinsPanel> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<PinInfo> get _found {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.pins;
    return [
      for (final p in widget.pins)
        if (p.name.toLowerCase().contains(q) ||
            p.pin.toLowerCase().contains(q) ||
            (p.header ?? '').toLowerCase().contains(q))
          p,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final found = _found;
    final head = theme.textTheme.labelMedium?.copyWith(color: muted);
    return _Collapsible(
      key: const ValueKey('overview-pins'),
      title: 'Pinos da placa (${widget.pins.length})',
      subtitle:
          'Só leitura. Os pinos de cada periférico se escolhem na aba '
          'Periféricos.',
      icon: Icons.settings_input_hdmi_outlined,
      children: [
        TextField(
          key: const ValueKey('pin-search'),
          controller: _search,
          onChanged: (v) => setState(() => _query = v),
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.search),
            hintText: 'Buscar por nome, pino ou conector',
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Limpar a busca',
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      _search.clear();
                      setState(() => _query = '');
                    },
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text(
            key: const ValueKey('pin-count'),
            'Mostrando ${found.length} de ${widget.pins.length}',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(flex: 4, child: Text('Nome', style: head)),
            Expanded(flex: 2, child: Text('Pino', style: head)),
            Expanded(flex: 2, child: Text('Direção', style: head)),
            Expanded(flex: 2, child: Text('Conferido', style: head)),
          ],
        ),
        const Divider(height: 8),
        SizedBox(
          height: (found.length * 32.0).clamp(32.0, 320.0),
          child: found.isEmpty
              ? const Center(child: Text('Nenhum pino encontrado.'))
              : ListView.builder(
                  itemCount: found.length,
                  itemExtent: 32,
                  itemBuilder: (context, i) {
                    final pin = found[i];
                    return MergeSemantics(
                      child: Row(
                        children: [
                          Expanded(
                            flex: 4,
                            child: Tooltip(
                              message: pin.conflict
                                  ? 'Compartilhado com outro sinal'
                                  : pin.name,
                              child: Text(
                                '${pin.name}${pin.conflict ? ' *' : ''}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          Expanded(flex: 2, child: Text(pin.pin, style: _mono)),
                          Expanded(flex: 2, child: Text(pin.direction)),
                          Expanded(flex: 2, child: Text(pin.confirmed)),
                        ],
                      ),
                    );
                  },
                ),
        ),
        if (widget.pins.any((p) => p.conflict))
          Text(
            '* pino compartilhado',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
      ],
    );
  }
}

// ---- a tela -------------------------------------------------------------

/// O corpo da aba: o cabeçalho e, abaixo, duas colunas numa janela larga.
class OverviewBody extends StatelessWidget {
  const OverviewBody({
    super.key,
    required this.view,
    required this.projectName,
    required this.board,
    required this.profiles,
    required this.dirty,
    required this.check,
    required this.busy,
    required this.boardLoading,
    required this.onCheck,
    required this.onOpenTab,
  });

  final PlatformView view;
  final String projectName;

  /// Null sem placa (simulação, ASIC) ou antes do `describe`.
  final BoardInfo? board;
  final ProfilesInfo? profiles;
  final bool dirty;
  final CheckSummary? check;
  final bool busy;

  /// A placa existe, mas o `describe` ainda não chegou.
  final bool boardLoading;
  final VoidCallback onCheck;
  final void Function(MigrationTab tab) onOpenTab;

  @override
  Widget build(BuildContext context) {
    final document = view.document;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OverviewHeader(
          projectName: projectName,
          target: view.target,
          boardTitle: board?.title ?? view.board,
          platformPath: view.platform,
          dirty: dirty,
          check: check,
          busy: busy,
          onCheck: onCheck,
          onOpenTab: onOpenTab,
        ),
        SideBySide(
          left: [
            MemoryMapPanel(
              rows: buildMemoryMap(view),
              onEdit: () => onOpenTab(MigrationTab.memory),
            ),
            PeripheralWindows(
              regions: view.peripherals,
              onEdit: () => onOpenTab(MigrationTab.peripherals),
            ),
          ],
          right: [
            CoreOverview(
              core: document['core'],
              profile: view.profile,
              profiles: profiles,
              narrowAddress: hasNarrowAddress(document),
              onEdit: () => onOpenTab(MigrationTab.core),
            ),
            if (board != null)
              BoardOverview(board: board!)
            else if (boardLoading)
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: Text('Consultando a placa…'),
              ),
          ],
        ),
      ],
    );
  }
}

/// Os botões da tela em cor neutra: o vermelho do tema não tem contraste no
/// fundo escuro.
ButtonStyle _quiet(BuildContext context) => TextButton.styleFrom(
  foregroundColor: Theme.of(context).colorScheme.secondary,
);
