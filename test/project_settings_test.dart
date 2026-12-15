import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/widgets/project_settings.dart';

void main() {
  Future<PendingDocument> open(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final pending = PendingDocument({
      'platform': 'teste',
      'board': 'auto',
      'boards': <dynamic>['de0-cv'],
      'top': 'Project/teste_board',
      'profiles': '../matrix.yaml',
      'strict_periph': true,
      'console': 'jtag',
      'clocks': {
        'core': {'mhz': 50, 'phase_ps': 8250},
        'mem': {'mhz': 100},
      },
      'io': {
        'video': {'pixel_format': 'indexed', 'fb_width': 320, 'fb_height': 200},
      },
      'interrupts': {
        'mtime_hz': 1000000,
        'plic': {'priority_bits': 3},
        'sources': <dynamic>[
          {'name': 'UART_JTAG', 'id': 2},
        ],
      },
      'generate': {
        'specs': {'path': 'a.specs'},
        'bank_specs': <dynamic>[
          {'path': 'b.specs'},
        ],
      },
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => ProjectSettings(
                pending: pending,
                revision: 0,
                onChanged: () => setState(() {}),
              ),
            ),
          ),
        ),
      ),
    );
    return pending;
  }

  testWidgets('os cartões mostram os ajustes e gravam o que muda', (
    tester,
  ) async {
    final pending = await open(tester, const Size(1400, 1600));
    for (final title in ['Projeto', 'Relógios', 'Interrupções', 'Vídeo']) {
      expect(find.text(title), findsOneWidget);
    }
    await tester.enterText(
      find.byKey(const ValueKey('setting:clocks.core.mhz@0')),
      '80',
    );
    await tester.tap(find.byKey(const ValueKey('setting:strict_periph')));
    await tester.pump();
    expect(valueAt(pending.current, ['clocks', 'core', 'mhz']), 80);
    expect(pending.current['strict_periph'], isFalse);
    // Os caminhos vêm fechados.
    expect(find.text('Entidade do topo'), findsNothing);
    await tester.tap(find.text('Arquivos gerados'));
    await tester.pumpAndSettle();
    expect(find.text('Entidade do topo'), findsOneWidget);
  });

  testWidgets('cabe numa janela estreita', (tester) async {
    await open(tester, const Size(560, 1600));
    expect(tester.takeException(), isNull);
  });
}
