import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/app_state.dart';
import 'package:platform_app/src/pages/home_page.dart';
import 'package:platform_app/src/settings.dart';
import 'package:platform_app/src/tools/models.dart';
import 'package:platform_app/src/tools/runner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

void main() {
  late Directory root;
  late FakeRunner runner;
  late AppState state;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    root = tempDir(addTearDown);
    runner = FakeRunner();
    state = AppState(
      Settings(projects: p.join(root.path, 'projetos')),
      fakeApi(runner, root),
    )..description = BaseDescription(fixtureData('describe'));
  });

  Future<void> open(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 2200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: HomePage(state: state)));
  }

  Future<void> chooseBoard(WidgetTester tester, String title) async {
    await tester.tap(find.byKey(const ValueKey('board')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(title).last);
    await tester.pumpAndSettle();
  }

  /// Abre a página [step] da criação (0 é a primeira).
  Future<void> goTo(WidgetTester tester, int step) async {
    await tester.tap(find.byKey(ValueKey('step-$step')));
    await tester.pumpAndSettle();
  }

  ChoiceChip chip(WidgetTester tester, String target) =>
      tester.widget<ChoiceChip>(find.byKey(ValueKey('target-$target')));

  testWidgets('os alvos ficam como o describe informa', (tester) async {
    await open(tester);
    expect(chip(tester, 'fpga').onSelected, isNotNull);
    expect(chip(tester, 'simulation').onSelected, isNull);
    expect(chip(tester, 'asic').onSelected, isNull);
    expect(find.textContaining('indisponível'), findsNWidgets(2));
  });

  testWidgets('um alvo sem placa que o Tools oferecer não pede placa', (
    tester,
  ) async {
    // O que o contrato descreve para a simulação a partir do Tools 1.50.0.
    final data = fixtureData('describe');
    final simulation = (data['targets'] as List)[1] as Map<String, dynamic>;
    simulation['available'] = true;
    simulation['defaults'] = {
      'rom_bytes': 65536,
      'ram_bytes': 65536,
      'icache_bits': 0,
      'dcache_bits': 0,
    };
    simulation['peripherals'] = [
      {
        'offer': 'timer',
        'key': 'TIMER0',
        'kind': 'timer',
        'block': {'kind': 'timer'},
        'signals': <String>[],
      },
    ];
    state.description = BaseDescription(data);
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('target-simulation')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('board')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('project-name')), 'x');
    await goTo(tester, 2);
    expect(find.text('padrão: 65536'), findsNWidgets(2));
    await goTo(tester, 3);
    expect(find.byKey(const ValueKey('offer-timer')), findsOneWidget);
  });

  testWidgets('a placa mostra os padrões e as ofertas', (tester) async {
    await open(tester);
    await tester.enterText(find.byKey(const ValueKey('project-name')), 'x');
    await chooseBoard(tester, 'Terasic DE0-CV');
    await goTo(tester, 2);
    expect(find.text('padrão: 126976'), findsOneWidget);
    await goTo(tester, 3);
    expect(find.byKey(const ValueKey('offer-ledr')), findsOneWidget);
    expect(find.byKey(const ValueKey('console')), findsNothing);
    await goTo(tester, 0);
    await chooseBoard(tester, state.description!.board('de2-115')!.title);
    await goTo(tester, 3);
    expect(find.byKey(const ValueKey('console')), findsOneWidget);
  });

  testWidgets('a criação anda em páginas e guarda as escolhas', (tester) async {
    await open(tester);
    expect(find.byKey(const ValueKey('custom-core')), findsNothing);
    expect(find.byKey(const ValueKey('create-project')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('project-name')), 'x');
    await chooseBoard(tester, 'Terasic DE0-CV');
    await tester.tap(find.byKey(const ValueKey('next-step')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('custom-core')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('next-step')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('ram')), '64K');
    await tester.tap(find.byKey(const ValueKey('previous-step')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('next-step')));
    await tester.pumpAndSettle();
    expect(find.text('64K'), findsOneWidget);
  });

  testWidgets('a base desatualizada é avisada e pode ser atualizada', (
    tester,
  ) async {
    state.base = BaseStatus({'present': true, 'update_available': true});
    await open(tester);
    expect(find.byKey(const ValueKey('update-base')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('update-base')));
    await tester.pumpAndSettle();
    expect(runner.calls, isNotEmpty);
    expect(runner.calls.first.command, containsAllInOrder(['base', 'status']));
  });

  testWidgets('criar manda o spec só com o que foi escolhido', (tester) async {
    // A resposta é um erro, para a tela ficar e mostrar o motivo.
    runner.answer = (call, onLog, _) {
      onLog?.call('==> Platform');
      return fixtureResult('err_unknown_board');
    };
    await open(tester);
    await tester.enterText(
      find.byKey(const ValueKey('project-name')),
      'Meu Projeto',
    );
    await chooseBoard(tester, 'Terasic DE0-CV');
    await goTo(tester, 2);
    await tester.enterText(find.byKey(const ValueKey('ram')), '64K');
    await tester.enterText(find.byKey(const ValueKey('dcache')), '0');
    await goTo(tester, 3);
    await tester.tap(find.byKey(const ValueKey('offer-ledr')));
    await tester.tap(find.byKey(const ValueKey('create-project')));
    await tester.pumpAndSettle();
    expect(runner.calls.single.json, {
      'schema_version': 1,
      'name': 'Meu Projeto',
      'target': 'fpga',
      'board': 'de0-cv',
      'software': true,
      'ram': '64K',
      'dcache_bits': 0,
      'peripherals': ['ledr'],
      'generate': true,
    });
    expect(find.textContaining("unknown board 'nope'"), findsOneWidget);
    expect(find.textContaining('==> Platform'), findsOneWidget);
    expect(Directory(state.settings.projects).listSync(), isEmpty);
  });

  testWidgets('sem nome ou placa nada é executado', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('next-step')));
    await tester.pump();
    expect(find.text('Dê um nome ao projeto.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('project-name')), 'x');
    await goTo(tester, 3);
    expect(find.text('Escolha a placa.'), findsOneWidget);
    expect(find.byKey(const ValueKey('create-project')), findsNothing);
    expect(runner.calls, isEmpty);
  });

  testWidgets('a criação em andamento pode ser cancelada', (tester) async {
    runner.answer = (call, _, cancel) async {
      await cancel!.whenCancelled;
      return RunResult(137, '', '', outcome: RunOutcome.cancelled);
    };
    await open(tester);
    await tester.enterText(find.byKey(const ValueKey('project-name')), 'x');
    await chooseBoard(tester, 'Terasic DE0-CV');
    await goTo(tester, 3);
    await tester.tap(find.byKey(const ValueKey('create-project')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('cancel-operation')));
    await tester.pumpAndSettle();
    expect(find.text('Operação cancelada.'), findsOneWidget);
    expect(Directory(state.settings.projects).listSync(), isEmpty);
  });

  testWidgets('sem a base descrita a tela mostra o motivo e deixa tentar', (
    tester,
  ) async {
    state.description = null;
    state.message = 'Preparando a base: ${jsonEncode('sem rede')}';
    await open(tester);
    expect(find.text('Preparar a base'), findsOneWidget);
    expect(find.textContaining('sem rede'), findsOneWidget);
    expect(find.byKey(const ValueKey('create-project')), findsNothing);
  });
}
