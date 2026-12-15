/// O que o app mostra de uma migração para outra placa: o relatório do que vai
/// e as pendências. As regras são do `project migrate` do Tools; aqui só se
/// mostra a mensagem dele e se manda de volta a opção escolhida.
library;

import 'package:material_ui/material_ui.dart';

import '../tools/changes.dart';
import '../tools/models.dart';

/// As abas do editor onde uma pendência se resolve, pelo índice delas.
enum MigrationTab {
  core(1, 'Núcleo'),
  memory(2, 'Memória'),
  peripherals(3, 'Periféricos'),
  others(4, 'Outros'),
  software(7, 'Software');

  const MigrationTab(this.position, this.label);

  final int position;
  final String label;
}

/// A aba de uma pendência, pelo caminho dela no documento; null fora dele.
MigrationTab? migrationTab(MigrationItem item) {
  if (item.code.startsWith('app_')) return MigrationTab.software;
  final path = item.path;
  if (path.isEmpty) return null;
  return switch (path.first) {
    'core' => MigrationTab.core,
    'memory' || 'boot' || 'instr_banks' || 'reserved' => MigrationTab.memory,
    'peripherals' || 'console' => MigrationTab.peripherals,
    _ => MigrationTab.others,
  };
}

const _titles = {
  'memory_type': 'Tipo de memória',
  'memory_size': 'Tamanho de memória',
  'memory_grow': 'A memória pode crescer',
  'sdram_split': 'Divisão da SDRAM',
  'peripheral_missing': 'Periférico que a placa não tem',
  'peripheral_pins': 'Pinos escolhidos',
  'peripheral_width': 'Número de pinos',
  'peripheral_variant': 'Periférico muda com a placa',
  'peripheral_omitted': 'Periférico opcional fora do hardware',
  'console': 'Console',
  'clock': 'Relógio do núcleo',
  'clock_check': 'Conferir o timing',
  'clock_mem': 'Relógio da memória',
  'clock_tuning': 'Ajuste do relógio da memória',
  'video_mode': 'Modo de vídeo',
  'video_missing': 'Vídeo',
  'video_bits': 'Cores do vídeo',
  'video_framebuffer': 'Framebuffer',
  'io_missing': 'Entradas e saídas',
  'app_config': 'Configuração de uma aplicação',
  'app_cable': 'Cabo JTAG de uma aplicação',
  'app_drivers': 'Drivers das aplicações',
  'config_custom': 'Suas mudanças no config.yaml',
  'config_board': 'Valores da placa antiga',
  'boot_memory': 'Seu boot_memory.S',
  'platform_files': 'Arquivos da pasta da plataforma',
  'modules_changed': 'Mudanças nos módulos',
  'base_version': 'Versão da base',
  'workspace_files': 'Arquivos que não foram levados',
  'components': 'Componentes do paths.yaml',
  'top': 'Topo',
  'check': 'Erro da conferência',
};

IconData _icon(String severity) => switch (severity) {
  'error' => Icons.error,
  'warning' => Icons.warning_amber,
  _ => Icons.info_outline,
};

class _Item extends StatelessWidget {
  const _Item(this.item, {this.actions = const []});

  final MigrationItem item;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      key: ValueKey('pending-${item.id}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            _icon(item.severity),
            size: 20,
            color: item.blocking ? scheme.error : scheme.outline,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_titles[item.code] ?? item.code}'
                  '${item.path.isEmpty ? '' : '  (${item.path.join('.')})'}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                SelectableText(item.message),
                if (actions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(spacing: 8, runSpacing: 4, children: actions),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Os itens que impedem gerar vêm primeiro.
List<MigrationItem> _ordered(List<MigrationItem> items) => [
  for (final severity in const ['error', 'warning', 'note'])
    for (final item in items)
      if (item.severity == severity) item,
];

String _summary(List<MigrationItem> items) {
  final blocking = items.where((i) => i.blocking).length;
  return blocking == 0
      ? 'Nada impede gerar o hardware.'
      : '$blocking impedem gerar o hardware.';
}

/// As pendências abertas de um projeto migrado, com as opções do Tools e o
/// atalho para a aba onde se editam.
class PendingList extends StatelessWidget {
  const PendingList({
    super.key,
    required this.items,
    required this.onResolve,
    required this.onGo,
    this.from,
    this.enabled = true,
  });

  final List<MigrationItem> items;

  /// A placa de onde o projeto veio.
  final String? from;
  final bool enabled;
  final void Function(List<MigrationItem> items, [List<Change> changes])
  onResolve;
  final void Function(MigrationItem item, [MigrationOption? option]) onGo;

  List<Widget> _actions(MigrationItem item) {
    final tab = migrationTab(item);
    return [
      for (final option in item.options)
        if (option.changes case final changes?)
          OutlinedButton(
            key: ValueKey('resolve-${item.id}-${option.id}'),
            onPressed: enabled ? () => onResolve([item], changes) : null,
            child: Text(option.label),
          )
        else if (tab != null)
          OutlinedButton(
            key: ValueKey('resolve-${item.id}-${option.id}'),
            onPressed: enabled ? () => onGo(item, option) : null,
            child: Text('${option.label} (aba ${tab.label})'),
          ),
      if (tab != null)
        TextButton(
          key: ValueKey('go-${item.id}'),
          onPressed: () => onGo(item),
          child: Text('Ir para ${tab.label}'),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final others = [
      for (final item in items)
        if (!item.blocking) item,
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Pendências da migração${from == null ? '' : ' (da $from)'}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              '${_summary(items)} Escolha uma opção, ou ajuste na aba e salve: '
              'salvar o campo apontado também resolve.',
            ),
            for (final item in _ordered(items))
              _Item(item, actions: _actions(item)),
            if (others.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const ValueKey('dismiss-notes'),
                  onPressed: enabled ? () => onResolve(others) : null,
                  child: const Text('Dar por vistos os avisos e as notas'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// O relatório de um `project migrate`, antes ou depois de criar.
class MigrationReport extends StatelessWidget {
  const MigrationReport({super.key, required this.result});

  final MigrationResult result;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleMedium;
    final pending = result.pending;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('O que vai para o projeto novo', style: style),
        Text('Extensões: ${result.extensions.join(', ')}'),
        for (final m in result.memories)
          Text(
            'Memória de ${m['side'] == 'data' ? 'dados' : 'instruções'}: '
            '${m['type']}, ${m['size']}',
          ),
        Text('Periféricos: ${result.peripherals.join(', ')}'),
        Text('Console: ${result.console}'),
        Text(
          'Aplicações: ${result.software.isEmpty ? 'nenhuma' : result.software.join(', ')}',
        ),
        const SizedBox(height: 12),
        Text('Pendências (${pending.length})', style: style),
        Text(
          pending.isEmpty
              ? 'Nenhuma: o projeto é criado e o hardware gerado.'
              : '${_summary(pending)} Elas são resolvidas no projeto novo.',
        ),
        for (final item in _ordered(pending)) _Item(item),
      ],
    );
  }
}
