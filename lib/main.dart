import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'src/app_state.dart';
import 'src/exit_guard.dart';
import 'src/pages/home_page.dart';
import 'src/theme.dart';

void main() => runApp(const PlatformApp());

class PlatformApp extends StatefulWidget {
  const PlatformApp({super.key});

  @override
  State<PlatformApp> createState() => _PlatformAppState();
}

class _PlatformAppState extends State<PlatformApp> {
  AppState? _loaded;

  late final Future<AppState> _state = AppState.load().then((state) {
    _loaded = state;
    unawaited(state.start());
    return state;
  });

  @override
  Widget build(BuildContext context) {
    return ExitGuard(work: () => _loaded?.runner.work, child: _app());
  }

  Widget _app() {
    return FutureBuilder<AppState>(
      future: _state,
      builder: (context, snap) {
        final state = snap.data;
        if (state == null) {
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: insperTheme(Brightness.light),
            home: const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        return ListenableBuilder(
          listenable: state,
          builder: (context, _) => MaterialApp(
            title: 'Platform App',
            debugShowCheckedModeBanner: false,
            theme: insperTheme(Brightness.light),
            darkTheme: insperTheme(Brightness.dark),
            themeMode: state.themeMode,
            home: HomePage(state: state),
          ),
        );
      },
    );
  }
}
