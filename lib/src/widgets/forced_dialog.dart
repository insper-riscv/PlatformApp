/// O pop-up que avisa o que uma escolha ligou ou desligou em outra parte.
library;

import 'package:material_ui/material_ui.dart';

import '../forced_choices.dart';

/// Mostra [forced] e espera a pessoa fechar. Não faz nada se a lista é vazia.
Future<void> showForcedDialog(BuildContext context, List<Forced> forced) {
  if (forced.isEmpty) return Future.value();
  return showDialog<void>(
    context: context,
    builder: (context) => ForcedDialog(forced: forced),
  );
}

class ForcedDialog extends StatelessWidget {
  const ForcedDialog({super.key, required this.forced});

  final List<Forced> forced;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final allOn = forced.every((f) => f.on);
    return AlertDialog(
      key: const ValueKey('forced-dialog'),
      icon: Icon(
        allOn ? Icons.auto_fix_high : Icons.sync_alt,
        color: theme.colorScheme.primary,
      ),
      title: Text(
        allOn ? 'Ligado automaticamente' : 'Ajustado automaticamente',
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Essa escolha exige outras mudanças no projeto:'),
            const SizedBox(height: 12),
            for (final f in forced)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      f.on
                          ? Icons.add_circle_outline
                          : Icons.remove_circle_outline,
                      size: 18,
                      color: f.on ? Colors.green : theme.colorScheme.error,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: f.extension,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            TextSpan(
                              text: f.on
                                  ? ' foi ligada porque ${f.reason}.'
                                  : ' foi desligada porque ${f.reason}.',
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          key: const ValueKey('forced-ok'),
          onPressed: () => Navigator.pop(context),
          child: const Text('Entendi'),
        ),
      ],
    );
  }
}
