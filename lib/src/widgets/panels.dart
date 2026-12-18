/// O que as telas mostram de uma operação: o andamento ao vivo com o botão de
/// cancelar, os achados do Tools e o texto de saída.
library;

import 'package:material_ui/material_ui.dart';

import '../tools/envelope.dart';

/// Saída ao vivo de uma operação em andamento ou já terminada.
class OperationPanel extends StatelessWidget {
  const OperationPanel({
    super.key,
    required this.running,
    required this.lines,
    this.status = '',
    this.onCancel,
    this.height = 140,
    this.progress,
  });

  /// No lugar da barra sem fim, quando a operação tem andamento próprio.
  final Widget? progress;

  final bool running;
  final List<String> lines;
  final String status;
  final VoidCallback? onCancel;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (!running && lines.isEmpty && status.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (running) progress ?? const LinearProgressIndicator(),
        if (status.isNotEmpty || running)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(child: SelectableText(status, maxLines: 4)),
                if (running && onCancel != null)
                  OutlinedButton.icon(
                    key: const ValueKey('cancel-operation'),
                    onPressed: onCancel,
                    icon: const Icon(Icons.stop),
                    label: const Text('Cancelar'),
                  ),
              ],
            ),
          ),
        if (lines.isNotEmpty)
          Container(
            height: height,
            decoration: BoxDecoration(
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            padding: const EdgeInsets.all(8),
            child: SingleChildScrollView(
              reverse: true,
              child: SizedBox(
                width: double.infinity,
                child: SelectableText(
                  lines.join('\n'),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Os achados que o Tools devolveu.
class ProblemList extends StatelessWidget {
  const ProblemList({super.key, required this.problems});

  final List<Problem> problems;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final problem in problems)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  switch (problem.severity) {
                    'error' => Icons.error,
                    'warning' => Icons.warning,
                    _ => Icons.info_outline,
                  },
                  size: 18,
                  color: problem.isError ? scheme.error : scheme.secondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SelectableText(
                    '[${problem.code}] ${problem.message}'
                    '${problem.path == null ? '' : '  (${problem.path!.join('.')})'}',
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Pergunta antes de perder alterações.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String accept,
  String refuse = 'Continuar editando',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(refuse),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(accept),
          ),
        ],
      ),
    ) ??
    false;
