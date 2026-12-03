/// O que o `asic generate` e o `asic check` respondem, como veio do Tools.
library;

import 'package:material_ui/material_ui.dart';

import '../tools/envelope.dart';
import '../tools/models.dart';
import 'panels.dart';

const _mono = TextStyle(fontFamily: 'monospace', fontSize: 12);

class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 4),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );
}

/// Uma lista longa, fechada até o usuário abrir.
class _Details extends StatelessWidget {
  const _Details(this.title, this.lines);

  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: Text(title),
    tilePadding: EdgeInsets.zero,
    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
    children: [SelectableText(lines.join('\n'), style: _mono)],
  );
}

class _Macros extends StatelessWidget {
  const _Macros(this.macros);

  final List<AsicMacro> macros;

  @override
  Widget build(BuildContext context) => Table(
    columnWidths: const {
      0: IntrinsicColumnWidth(),
      1: FixedColumnWidth(90),
      2: FlexColumnWidth(),
    },
    children: [
      const TableRow(
        children: [Text('Macro  '), Text('Instâncias'), Text('Generics')],
      ),
      for (final m in macros)
        TableRow(
          children: [
            Text('${m.name}  ', style: _mono),
            Text('${m.instances ?? ''}', style: _mono),
            Text(
              [for (final e in m.generics.entries) '${e.key}=${e.value}']
                  .join(', '),
              style: _mono,
            ),
          ],
        ),
    ],
  );
}

/// O relatório do `asic check`.
class AsicReportView extends StatelessWidget {
  const AsicReportView({
    super.key,
    required this.report,
    required this.problems,
  });

  final AsicReport report;
  final List<Problem> problems;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final init = report.initValues;
    final errors = problems.where((p) => p.isError).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Section('Conferência'),
        Text(
          report.passed
              ? 'Aprovada na conferência estrutural (${report.top}).'
              : 'Reprovada (${report.top}), com $errors '
                    '${errors == 1 ? 'erro' : 'erros'}.',
          key: const ValueKey('asic-verdict'),
          style: TextStyle(
            color: report.passed ? null : scheme.error,
            fontWeight: FontWeight.bold,
          ),
        ),
        if (report.simulation == 'not run by this command')
          const Text(
            'A conferência não simula. A netlist só está verificada depois de '
            'os programas passarem em Simular, na aba Programas.',
          ),
        if (report.netlist == null)
          const Text('A síntese não rodou, então não há números da netlist.'),
        if (problems.isNotEmpty) ...[
          const _Section('Erros e avisos'),
          ProblemList(problems: problems),
        ],
        if (report.macros.isNotEmpty) ...[
          const _Section('Macros do projeto'),
          _Macros(report.macros),
        ],
        if (report.blackBoxes.isNotEmpty) ...[
          const _Section('Caixas-pretas na netlist'),
          _Macros(report.blackBoxes),
        ],
        if (init != null) ...[
          const _Section('Valores iniciais'),
          Text('Bits com reset: ${init['reset_covered']}'),
          Text(
            'Bits sem reset que contam com o valor inicial do VHDL, ignorado '
            'num ASIC: ${init['power_up']}',
          ),
          Text('Bits sem reset e sem valor inicial: ${init['no_init']}'),
          if (report.initItems.isNotEmpty)
            _Details('Sinais sem reset (${report.initItems.length})', [
              for (final i in report.initItems)
                '${i.signal}  ${i.bits} bits  '
                    '${i.init ? 'com valor inicial' : 'sem valor inicial'}',
            ]),
        ],
        if (report.cells != null) ...[
          const _Section('Células'),
          Text('Total: ${report.cells}'),
          Text('Bits de flip-flop: ${report.flipFlopBits}'),
          Text('Multiplicadores: ${report.multipliers}'),
          if (report.cellTypes.isNotEmpty)
            _Details('Por tipo (${report.cellTypes.length})', [
              for (final e in report.cellTypes.entries) '${e.key}  ${e.value}',
            ]),
          if (report.inferredMemories.isNotEmpty)
            _Details(
              'Memórias feitas de lógica (${report.inferredMemories.length})',
              [
                for (final m in report.inferredMemories)
                  '${m['name']}  ${m['words']} x ${m['width']}',
              ],
            ),
        ],
        if (report.netlist != null) ...[
          const _Section('Arquivos, a partir de hardware/'),
          SelectableText('Netlist: ${report.netlist}', style: _mono),
          SelectableText('Relatório: ${report.report}', style: _mono),
        ],
      ],
    );
  }
}

/// O que o `asic generate` escreveu.
class AsicFilesView extends StatelessWidget {
  const AsicFilesView({super.key, required this.files});

  final AsicFiles files;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const _Section('Gerado, a partir de hardware/'),
      Text('Topo: ${files.top}'),
      SelectableText(
        [for (final e in files.files.entries) '${e.key}: ${e.value}']
            .join('\n'),
        style: _mono,
      ),
      _Details('Fontes (${files.sources.length})', files.sources),
      if (files.macros.isNotEmpty) ...[
        const _Section('Macros a fornecer'),
        _Macros(files.macros),
      ],
    ],
  );
}
