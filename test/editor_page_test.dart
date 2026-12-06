import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/pages/editor_page.dart';
import 'package:platform_app/src/project.dart';
import 'package:platform_app/src/software.dart';
import 'package:platform_app/src/tools/runner.dart';

import 'support.dart';

void main() {
  late Directory root;
  late FakeRunner runner;

  /// Respostas fora do padrão, pelo nome da fixture.
  late Map<String, RunResult> answers;

  setUp(() {
    root = tempDir(addTearDown);
    answers = {};
    runner = FakeRunner((call, _, _) {
      if (call.command.first != 'riscv-tools') return RunResult(0, '', '');
      final name = fixtureFor(call.command);
      return answers[name] ?? fixtureResult(name);
    });
  });

  Future<Project> open(
    WidgetTester tester, {
    bool legacy = false,
    bool software = false,
    bool sdk = false,
  }) async {
    final project = makeProject(
      root,
      legacy: legacy,
      software: software,
      sdk: sdk,
    );
    await tester.binding.setSurfaceSize(const Size(1300, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: EditorPage(project: project, api: fakeApi(runner, root)),
      ),
    );
    await tester.pumpAndSettle();
    return project;
  }

  Future<void> tab(WidgetTester tester, String name) async {
    await tester.tap(find.widgetWithText(Tab, name));
    await tester.pumpAndSettle();
  }

  Future<void> act(WidgetTester tester, String action) async {
    await tester.tap(find.byKey(ValueKey('action-$action')));
    await tester.pumpAndSettle();
  }

  bool enabled(WidgetTester tester, String action) =>
      tester
          .widget<TextButton>(find.byKey(ValueKey('action-$action')))
          .onPressed !=
      null;

  Iterable<Call> applies() =>
      runner.calls.where((c) => c.command.contains('apply'));

  const size = ValueKey('size-data-0');

  /// Leva até um item que a lista da aba talvez ainda não tenha construído.
  Future<void> reach(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
    }
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, Finder finder) async {
    await reach(tester, finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> editRam(WidgetTester tester, [String value = '32M']) async {
    await tab(tester, 'Memória');
    await reach(tester, find.byKey(size));
    await tester.enterText(find.byKey(size), value);
    await tester.pump();
  }

  String text(WidgetTester tester, Key key) => tester
      .widget<EditableText>(
        find.descendant(
          of: find.byKey(key),
          matching: find.byType(EditableText),
        ),
      )
      .controller
      .text;

  List<Object?> sent() => applies().single.json['changes'] as List<Object?>;

  testWidgets('abre pelo show e pelo describe da placa, sem ler o YAML', (
    tester,
  ) async {
    await open(tester);
    expect(runner.calls.map((c) => fixtureFor(c.command)), [
      'show',
      'describe',
    ]);
    expect(runner.calls[1].command, containsAllInOrder(['--board', 'de0-cv']));
    expect(find.textContaining('Terasic DE0-CV'), findsOneWidget);
    expect(enabled(tester, 'save'), isFalse);
  });

  testWidgets('conferir com alterações é um apply sem gravar', (tester) async {
    await open(tester);
    await editRam(tester);
    expect(enabled(tester, 'save'), isTrue);
    await act(tester, 'check');
    final call = applies().single;
    expect(call.command, contains('--dry-run'));
    expect(call.json['changes'], [
      {
        'op': 'set',
        'path': ['memory', 'data', 0, 'size'],
        'value': '32M',
      },
    ]);
    expect(find.textContaining('reserved.tohost.base'), findsOneWidget);
    expect(enabled(tester, 'save'), isTrue);
  });

  testWidgets('conferir sem alterações é o check', (tester) async {
    await open(tester);
    await act(tester, 'check');
    expect(
      runner.calls.last.command,
      containsAllInOrder(['platform', 'check']),
    );
    expect(find.text('A plataforma passa na conferência.'), findsOneWidget);
  });

  testWidgets('salvar manda a revisão lida e relê o arquivo', (tester) async {
    await open(tester);
    await editRam(tester);
    await act(tester, 'save');
    final call = applies().single;
    expect(call.json['revision'], fixtureData('show')['revision']);
    expect(call.json['derive'], isTrue);
    expect(call.command, isNot(contains('--dry-run')));
    expect(fixtureFor(runner.calls.last.command), 'show');
    expect(enabled(tester, 'save'), isFalse);
    expect(find.textContaining('Salvo.'), findsOneWidget);
  });

  testWidgets(
    'um resultado com erro não perde as alterações e mostra os achados',
    (tester) async {
      answers['apply'] = fixtureResult('err_check_failed');
      await open(tester);
      await editRam(tester);
      await act(tester, 'save');
      expect(find.textContaining('[console]'), findsOneWidget);
      expect(find.textContaining('peripherals.UART'), findsOneWidget);
      expect(enabled(tester, 'save'), isTrue);
    },
  );

  testWidgets('arquivo mudado por fora: oferece reler', (tester) async {
    answers['apply'] = fixtureResult('err_stale_revision');
    await open(tester);
    await editRam(tester);
    await act(tester, 'save');
    expect(find.text('O arquivo mudou'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Reler'));
    await tester.pumpAndSettle();
    expect(enabled(tester, 'save'), isFalse);
  });

  testWidgets('gerar chama o apply com --generate, mesmo sem alterações', (
    tester,
  ) async {
    await open(tester);
    await act(tester, 'generate');
    final call = applies().single;
    expect(call.command, contains('--generate'));
    expect(call.json['changes'], isEmpty);
  });

  testWidgets('descartar e sair pedem confirmação', (tester) async {
    await open(tester);
    await editRam(tester);
    final back = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(back, isTrue);
    expect(find.text('Descartar alterações?'), findsOneWidget);
    await tester.tap(find.text('Continuar editando'));
    await tester.pumpAndSettle();
    expect(enabled(tester, 'save'), isTrue);
    await act(tester, 'discard');
    await tester.tap(find.widgetWithText(FilledButton, 'Descartar'));
    await tester.pumpAndSettle();
    expect(enabled(tester, 'save'), isFalse);
    expect(applies(), isEmpty);
  });

  testWidgets('uma operação em andamento pode ser cancelada', (tester) async {
    await open(tester);
    runner.answer = (call, _, cancel) async {
      if (!call.command.contains('apply')) {
        return fixtureResult(fixtureFor(call.command));
      }
      await cancel!.whenCancelled;
      return RunResult(137, '', '', outcome: RunOutcome.cancelled);
    };
    await tester.tap(find.byKey(const ValueKey('action-generate')));
    await tester.pump();
    expect(enabled(tester, 'check'), isFalse);
    await tester.tap(find.byKey(const ValueKey('cancel-operation')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Operação cancelada.'), findsOneWidget);
    expect(enabled(tester, 'check'), isTrue);
  });

  testWidgets('periféricos: acrescentar a oferta, por tipo, remover', (
    tester,
  ) async {
    await open(tester);
    await tab(tester, 'Periféricos');
    // O que o projeto já tem não é oferecido de novo.
    expect(find.byKey(const ValueKey('add-offer-ledr')), findsNothing);
    await press(tester, find.byKey(const ValueKey('add-offer-kbd')));
    await press(tester, find.byKey(const ValueKey('add-by-type')));
    await tester.tap(find.byKey(const ValueKey('peripheral-kind')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Timer').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('peripheral-name')),
      'TIMER0',
    );
    await tester.tap(find.byKey(const ValueKey('add-by-kind')));
    await tester.pumpAndSettle();
    await press(tester, find.byTooltip('Remover LEDR'));
    await act(tester, 'check');
    final offer =
        (fixtureData('describe')['boards'] as List)
                .cast<Map<String, dynamic>>()
                .firstWhere((b) => b['name'] == 'de0-cv')['peripherals']
            as List;
    expect(applies().single.json['changes'], [
      {
        'op': 'set',
        'path': ['peripherals', 'KBD'],
        'value': offer.firstWhere((o) => (o as Map)['offer'] == 'kbd')['block'],
      },
      {
        'op': 'set',
        'path': ['peripherals', 'TIMER0'],
        'value': {'kind': 'timer', 'base': 'auto', 'size': 32},
      },
      {
        'op': 'delete',
        'path': ['peripherals', 'LEDR'],
      },
    ]);
  });

  testWidgets('núcleo: marcar uma extensão troca a lista inteira', (
    tester,
  ) async {
    await open(tester);
    await tab(tester, 'Núcleo');
    await press(tester, find.byKey(const ValueKey('core-M')));
    await act(tester, 'check');
    final change = sent().single as Map;
    expect(change['path'], ['core', 'extensions']);
    expect(change['value'], isNot(contains('M')));
    expect(change['value'], contains('Zicond'));
  });

  testWidgets('núcleo: o que a matriz não conhece continua na lista', (
    tester,
  ) async {
    final doc = fixtureJson('show');
    final core = ((doc['data'] as Map)['document'] as Map)['core'] as Map;
    (core['extensions'] as List).add('Xnova');
    answers['show'] = RunResult(0, jsonEncode(doc), '');
    await open(tester);
    await tab(tester, 'Núcleo');
    await press(tester, find.byKey(const ValueKey('core-M')));
    expect(find.byKey(const ValueKey('unknown-Xnova')), findsOneWidget);
    await act(tester, 'check');
    expect((sent().single as Map)['value'], contains('Xnova'));
  });

  testWidgets('os campos genéricos e o formulário andam juntos', (
    tester,
  ) async {
    await open(tester);
    await tab(tester, 'Memória');
    await press(tester, find.text('Todos os campos de memória'));
    const raw = ValueKey('field:memory.data.0.size@1');
    await reach(tester, find.byKey(raw));
    await tester.enterText(find.byKey(raw), '16M');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(size),
      -200,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(text(tester, size), '16M');
    await tester.enterText(find.byKey(size), '8M');
    await tester.pumpAndSettle();
    await reach(
      tester,
      find.byKey(const ValueKey('field:memory.data.0.size@2')),
    );
    expect(text(tester, const ValueKey('field:memory.data.0.size@2')), '8M');
  });

  testWidgets('memória: o tipo é escolhido entre os da placa', (tester) async {
    await open(tester);
    await tab(tester, 'Memória');
    await reach(tester, find.byKey(const ValueKey('type-data-onchip')));
    expect(find.byKey(const ValueKey('type-data-sram')), findsNothing);
    await press(tester, find.byKey(const ValueKey('type-data-onchip')));
    expect(find.byKey(const ValueKey('cache-data-0')), findsNothing);
    await act(tester, 'check');
    expect(
      sent(),
      containsAll([
        {
          'op': 'set',
          'path': ['memory', 'data', 0, 'type'],
          'value': 'onchip',
        },
        {
          'op': 'delete',
          'path': ['memory', 'data', 0, 'cache'],
        },
      ]),
    );
    // Voltar ao tipo salvo não deixa alteração.
    await press(tester, find.byKey(const ValueKey('type-data-sdram')));
    expect(enabled(tester, 'save'), isFalse);
  });

  testWidgets('periféricos: renomear e ver os campos de um cartão', (
    tester,
  ) async {
    await open(tester);
    await tab(tester, 'Periféricos');
    final name = find.byKey(const ValueKey('name-UART'));
    await reach(tester, name);
    await tester.enterText(name, 'CLINT');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.textContaining('Não dá para renomear UART'), findsOneWidget);
    await tester.enterText(name, 'SERIAL0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('peripheral-SERIAL0'));
    await press(
      tester,
      find.descendant(of: card, matching: find.text('Todos os campos')),
    );
    expect(
      find.descendant(
        of: card,
        matching: find.byKey(const ValueKey('add-field:peripherals.SERIAL0')),
      ),
      findsOneWidget,
    );
    await act(tester, 'check');
    expect(sent(), [
      {
        'op': 'rename',
        'path': ['peripherals', 'UART'],
        'to': 'SERIAL0',
      },
    ]);
  });

  testWidgets('uma base sem o SDK: a criação fica desligada com o motivo', (
    tester,
  ) async {
    final project = await open(tester);
    await tab(tester, 'Software');
    expect(find.text(sdkUnavailable(project)!), findsOneWidget);
    expect(find.byKey(const ValueKey('create-C')), findsNothing);
  });

  testWidgets('cria a aplicação em C++ pelo SDK da base', (tester) async {
    final project = await open(tester, sdk: true);
    await tab(tester, 'Software');
    await tester.tap(find.byKey(const ValueKey('create-C++')));
    await tester.pumpAndSettle();
    final scripts = '${project.workspace}/Platform/sdk/scripts';
    expect(
      runner.calls.map((call) => call.command),
      containsAllInOrder([
        [
          'bash',
          '$scripts/rv32-new',
          'cpp',
          softwareFolder(project, SoftwareLanguage.cpp),
        ],
        containsAllInOrder(['bash', '$scripts/rv32-project']),
      ]),
    );
    expect(find.textContaining('Projeto C++ criado'), findsOneWidget);
  });

  testWidgets(
    'projeto antigo: avisa, não deriva e atualiza os drivers ao gerar',
    (tester) async {
      answers['show'] = fixtureResult('legacy_show');
      final project = await open(
        tester,
        legacy: true,
        software: true,
        sdk: true,
      );
      expect(find.textContaining('formato antigo'), findsOneWidget);
      await act(tester, 'generate');
      expect(applies().single.json['derive'], isFalse);
      expect(
        runner.calls.last.command,
        containsAllInOrder([
          'bash',
          '${project.workspace}/scripts/rv32-project',
        ]),
      );
      expect(
        find.textContaining('Drivers da aplicação atualizados.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('uma plataforma que não carrega mostra os achados', (
    tester,
  ) async {
    answers['show'] = RunResult(
      1,
      fixtureText('err_check_failed.json')
          .replaceFirst('check_failed', 'invalid_platform'),
      '',
    );
    await open(tester);
    expect(find.textContaining('Não foi possível ler'), findsOneWidget);
    expect(find.textContaining('[console]'), findsOneWidget);
  });
}
