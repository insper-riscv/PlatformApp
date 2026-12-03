/// O fechamento do app: pela janela ou por um sinal, o que está em andamento
/// é cancelado antes de o processo terminar.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'tools/runner.dart';

class ExitGuard extends StatefulWidget {
  const ExitGuard({super.key, required this.work, required this.child});

  /// Null enquanto o app ainda carrega.
  final RunningWork? Function() work;
  final Widget child;

  @override
  State<ExitGuard> createState() => _ExitGuardState();
}

class _ExitGuardState extends State<ExitGuard> {
  late final AppLifecycleListener _window;
  final List<StreamSubscription<ProcessSignal>> _signals = [];

  Future<void> _shutdown() async => widget.work()?.shutdown();

  @override
  void initState() {
    super.initState();
    _window = AppLifecycleListener(
      onExitRequested: () async {
        await _shutdown();
        return AppExitResponse.exit;
      },
    );
    for (final signal in [
      ProcessSignal.sigterm,
      ProcessSignal.sigint,
      ProcessSignal.sighup,
    ]) {
      _signals.add(
        signal.watch().listen((_) async {
          await _shutdown();
          exit(0);
        }),
      );
    }
  }

  @override
  void dispose() {
    _window.dispose();
    for (final s in _signals) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
