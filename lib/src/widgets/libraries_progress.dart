/// A barra da geração das bibliotecas C e C++. O gerador não informa o
/// andamento, então a barra segue o tempo estimado.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../libraries.dart';

class LibrariesProgress extends StatefulWidget {
  const LibrariesProgress({super.key});

  @override
  State<LibrariesProgress> createState() => _LibrariesProgressState();
}

class _LibrariesProgressState extends State<LibrariesProgress> {
  late final Timer _timer;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(seconds: 1),
      (timer) => setState(() => _seconds = timer.tick),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  static String _clock(int seconds) =>
      '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final estimate = ProjectLibraries.estimate.inSeconds;
    final late = _seconds >= estimate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'A primeira vez leva cerca de 2 minutos; depois as bibliotecas ficam '
          'no projeto e são reaproveitadas.',
        ),
        const SizedBox(height: 4),
        // Passada a estimativa, a barra deixa de prometer quanto falta.
        LinearProgressIndicator(value: late ? null : _seconds / estimate),
        Text(
          late
              ? '${_clock(_seconds)}, mais que a estimativa de '
                    '${_clock(estimate)}'
              : '${_clock(_seconds)} de cerca de ${_clock(estimate)}',
        ),
      ],
    );
  }
}
