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
    final json = fixtureData('describe');
    for (final target in json['targets'] as List) {
      if ((target as Map)['name'] != 'fpga') target['available'] = false;
    }
    state.description = BaseDescription(json);
    await open(tester);
    expect(chip(tester, 'fpga').onSelected, isNotNull);
    expect(chip(tester, 'simulation').onSelected, isNull);
    expect(chip(tester, 'asic').onSelected, isNull);
    expect(find.textContaining('indisponível'), findsNWidgets(2));
  });

  Future<void> fill(WidgetTester tester) async {
    await tester.enterText(
      find.byKey(const ValueKey('project-name')),
      'Meu Projeto',
    );
    await chooseBoard(tester, 'Terasic DE0-CV');
  }

  /// O rascunho mexe em disco de verdade, fora do relógio falso do teste.
  Future<void> advance(WidgetTester tester, int step) async {
    await tester.runAsync(() => goTo(tester, step));
    await tester.pumpAndSettle();
  }

  testWidgets('a placa aparece em etiquetas, com as interfaces', (
    tester,
  ) async {
    await open(tester);
    await chooseBoard(tester, 'Terasic DE0-CV');
    for (final tag in [
      'cyclone-v',
      '18.480 ALMs',
      'LEDs: 10',
      'SDRAM 64 MB',
      'VGA',
      'PS/2 ×2',
      'Cartão SD',
    ]) {
      expect(find.widgetWithText(Chip, tag), findsOneWidget, reason: tag);
    }
  });

  testWidgets('sair do início cria o rascunho e mostra o que ele tem', (
    tester,
  ) async {
    runner.answer = (call, _, _) => draftAnswer(call);
    await open(tester);
    await fill(tester);
    await advance(tester, 1);
    expect(runner.calls.first.json, {
      'schema_version': 1,
      'name': 'Meu Projeto',
      'target': 'fpga',
      'board': 'de0-cv',
      'software': true,
      'generate': true,
    });
    expect(find.text('RV32I'), findsOneWidget);
    // Um projeto novo começa só com a base: o resto fica desligado.
    for (final name in ['M', 'Zmmul', 'Zicsr', 'Zifencei', 'AccessFaults']) {
      final chip = tester.widget<FilterChip>(
        find.byKey(ValueKey('core-$name')),
      );
      expect(chip.selected, isFalse, reason: name);
    }
    // Ligar o M tranca o Zmmul, que ele já inclui.
    await tester.tap(find.byKey(const ValueKey('core-M')));
    await tester.pumpAndSettle();
    final m = tester.widget<FilterChip>(find.byKey(const ValueKey('core-M')));
    expect(m.selected, isTrue);
    final zmmul = tester.widget<FilterChip>(
      find.byKey(const ValueKey('core-Zmmul')),
    );
    expect(zmmul.selected, isTrue);
    expect(zmmul.onSelected, isNull);

    await advance(tester, 2);
    expect(find.byKey(const ValueKey('address-bits')), findsOneWidget);
    expect(find.byKey(const ValueKey('boot-size')), findsOneWidget);
    // Padrões de um projeto novo: no Core, em blocos de RAM, sem cache.
    for (final side in ['instructions', 'data']) {
      final chip = tester.widget<ChoiceChip>(
        find.byKey(ValueKey('type-$side-onchip')),
      );
      expect(chip.selected, isTrue, reason: side);
      expect(find.byKey(ValueKey('cache-$side-0')), findsNothing);
    }
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(
            find.byKey(const ValueKey('boot-size')),
          )
          .initialValue,
      '2K',
    );
    expect(
      tester.widget<SwitchListTile>(find.byKey(const ValueKey('flash-banks'))),
      isA<SwitchListTile>().having((s) => s.value, 'value', isTrue),
    );
    expect(find.byKey(const ValueKey('base-instructions-0')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('size-data-0')), '32M');
    await tester.enterText(
      find.byKey(const ValueKey('base-data-0')),
      '0x50000000',
    );
    await advance(tester, 1);
    await advance(tester, 2);
    expect(find.text('32M'), findsOneWidget);
    expect(find.text('0x50000000'), findsOneWidget);

    await advance(tester, 3);
    expect(find.byKey(const ValueKey('peripheral-LEDS')), findsOneWidget);
    expect(find.byKey(const ValueKey('add-offer-kbd')), findsOneWidget);
    // O rascunho é um só enquanto o início não muda.
    expect(
      runner.calls.where((c) => c.command.contains('new-project')),
      hasLength(1),
    );
  });

  testWidgets('criar move o rascunho para a pasta de projetos', (tester) async {
    runner.answer = (call, _, _) => draftAnswer(call);
    await open(tester);
    await fill(tester);
    await advance(tester, 3);
    await tester.tap(find.byKey(const ValueKey('add-offer-kbd')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('create-project')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    expect(
      [
        for (final e in Directory(state.settings.projects).listSync())
          p.basename(e.path),
      ],
      ['meu-projeto'],
    );
    final apply = runner.calls.firstWhere((c) => c.command.contains('apply'));
    expect(apply.input, contains('KBD'));
  });

  testWidgets('criar com aplicação gera as bibliotecas do projeto pronto', (
    tester,
  ) async {
    runner.answer = (call, _, _) {
      final command = call.command;
      if (command.contains('build-libs')) {
        return fixtureResult(
          command.contains('--dry-run') ? 'libs_missing' : 'libs_generated',
        );
      }
      // O SDK falso: o `rv32-new` cria a aplicação na pasta pedida.
      if (command.length > 1 && command[1].endsWith('rv32-new')) {
        Directory(command.last).createSync(recursive: true);
        File(p.join(command.last, 'rv32.toml'))
            .writeAsStringSync('[project]\n');
        return RunResult(0, '', '');
      }
      if (command.first != 'riscv-tools') return RunResult(0, '', '');
      final result = draftAnswer(call);
      if (command.contains('new-project')) {
        final made = (jsonDecode(result.out) as Map)['data'] as Map;
        makeProject(Directory('${made['project']}'), sdk: true);
      }
      return result;
    };
    await open(tester);
    await fill(tester);
    await advance(tester, 3);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('create-project')));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    final libraries = runner.calls
        .where((c) => c.command.contains('build-libs'))
        .toList();
    expect(libraries, hasLength(2));
    expect(libraries.last.command, isNot(contains('--dry-run')));
    expect(libraries.last.mounts, [
      p.join(state.settings.projects, 'meu-projeto'),
    ]);
  });

  testWidgets('as três linguagens podem ser marcadas juntas', (tester) async {
    await open(tester);
    for (final name in ['cpp', 'rust']) {
      await tester.tap(find.byKey(ValueKey('language-$name')));
      await tester.pumpAndSettle();
    }
    for (final name in ['c', 'cpp', 'rust']) {
      final chip = tester.widget<FilterChip>(
        find.byKey(ValueKey('language-$name')),
      );
      expect(chip.selected, isTrue, reason: name);
    }
  });

  testWidgets('um erro do Tools mantém a primeira página', (tester) async {
    runner.answer = (call, onLog, _) {
      onLog?.call('==> Platform');
      return fixtureResult('err_unknown_board');
    };
    await open(tester);
    await fill(tester);
    await advance(tester, 1);
    expect(find.textContaining("unknown board 'nope'"), findsOneWidget);
    expect(find.byKey(const ValueKey('project-name')), findsOneWidget);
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
