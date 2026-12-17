import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/overview_map.dart';
import 'package:platform_app/src/pages/editor_page.dart';
import 'package:platform_app/src/theme.dart';
import 'package:platform_app/src/tools/envelope.dart';
import 'package:platform_app/src/tools/models.dart';
import 'package:platform_app/src/tools/runner.dart';
import 'package:platform_app/src/widgets/migration.dart';
import 'package:platform_app/src/widgets/overview.dart';

import 'support.dart';

/// O `platform show` da fixture, com [edit] aplicado ao `data`.
String showWith(void Function(Map<String, dynamic> data) edit) {
  final doc = fixtureJson('show');
  edit(doc['data'] as Map<String, dynamic>);
  return jsonEncode(doc);
}

/// Duas memórias de dados, com o que um Tools novo informa em `resolved`.
void twoDataMemories(Map<String, dynamic> data) {
  final memory = (data['document'] as Map)['memory'] as Map;
  (memory['data'] as List).add({
    'type': 'sram',
    'base': '0x50000000',
    'size': '1M',
    'on_bus': true,
  });
  (data['resolved'] as Map<String, dynamic>).addAll({
    'memories': [
      {
        'side': 'instructions',
        'index': 0,
        'type': 'emulated',
        'base': '0x00001000',
        'end': '0x00020000',
        'size_bytes': 126976,
        'on_bus': true,
      },
      {
        'side': 'data',
        'index': 0,
        'type': 'sdram',
        'base': '0x40000000',
        'end': '0x44000000',
        'size_bytes': 67108864,
        'on_bus': true,
      },
      {
        'side': 'data',
        'index': 1,
        'type': 'sram',
        'base': '0x50000000',
        'end': '0x50100000',
        'size_bytes': 1048576,
        'on_bus': true,
      },
    ],
    'holes': {
      'instructions': <Object>[],
      'data': [
        {'base': '0x44000000', 'size_bytes': 0x0C000000},
      ],
    },
    'data_roles': {'host_words_and_stack': 0, 'cache': 0, 'fetch': null},
  });
}

void main() {
  late Directory root;
  late FakeRunner runner;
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

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1400, 1800),
    ThemeData? theme,
    bool legacy = false,
  }) async {
    final project = makeProject(root, legacy: legacy);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: EditorPage(project: project, api: fakeApi(runner, root)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  group('cabeçalho', () {
    testWidgets('nome, alvo, placa em destaque, arquivo e estado', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Meu Projeto'), findsWidgets);
      expect(find.text('Placa FPGA'), findsOneWidget);
      expect(find.textContaining('Terasic DE0-CV'), findsOneWidget);
      expect(
        find.text('src/cyclone-v/meu-projeto/platform.yaml'),
        findsOneWidget,
      );
      expect(find.text('Arquivo salvo'), findsOneWidget);
      expect(find.text('Ainda não conferida nesta sessão.'), findsOneWidget);
      // O texto antigo, em linhas soltas, não volta.
      expect(find.textContaining('Plataforma:'), findsNothing);
      expect(find.textContaining('Mapa resolvido'), findsNothing);
    });

    testWidgets('copiar o caminho do platform.yaml', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('overview-copy-path')));
      await tester.pumpAndSettle();
      expect(copied, 'src/cyclone-v/meu-projeto/platform.yaml');
      expect(find.text('Caminho copiado'), findsOneWidget);
    });

    testWidgets('o Conferir da aba mostra o resultado', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('overview-check')));
      await tester.pumpAndSettle();
      expect(
        runner.calls.where((c) => c.command.contains('check')),
        hasLength(1),
      );
      expect(find.text('Passou na conferência'), findsOneWidget);
    });

    testWidgets('um erro leva à aba onde se trata', (tester) async {
      answers['check'] = RunResult(
        1,
        jsonEncode({
          'schema_version': 1,
          'command': 'platform.check',
          'tools_version': '1.62.0',
          'ok': false,
          'data': {'passed': false},
          'problems': [
            {
              'severity': 'error',
              'code': 'x',
              'message': 'Memória inválida',
              'path': ['memory', 'data', 0],
            },
          ],
        }),
        '',
      );
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('overview-check')));
      await tester.pumpAndSettle();
      expect(find.text('Não passou: 1 erro'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('overview-check-go')));
      await tester.pumpAndSettle();
      expect(
        DefaultTabController.of(tester.element(find.byType(TabBarView))).index,
        MigrationTab.memory.position,
      );
    });

    testWidgets('mexer no documento deixa o resultado desatualizado', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('overview-check')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Tab, 'Núcleo'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('core-Zihintpause')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Tab, 'Visão geral'));
      await tester.pumpAndSettle();
      expect(
        find.text('Passou na conferência (antes das últimas alterações)'),
        findsOneWidget,
      );
      expect(find.text('Alterações não salvas'), findsOneWidget);
    });
  });

  group('núcleo', () {
    testWidgets('base e extensões em chips, perfil como texto', (tester) async {
      await open(tester);
      expect(find.byKey(const ValueKey('overview-base-rv32i')), findsOneWidget);
      expect(find.byKey(const ValueKey('overview-base-rv32e')), findsOneWidget);
      expect(find.byKey(const ValueKey('overview-base-rv64i')), findsOneWidget);
      for (final e in ['M', 'Zifencei', 'Zicntr', 'Zihpm', 'Interrupts']) {
        expect(find.byKey(ValueKey('overview-ext-$e')), findsOneWidget);
      }
      expect(
        tester
            .widget<SelectableText>(
              find.byKey(const ValueKey('overview-profile')),
            )
            .data,
        'rv32im_zicclsm_zicntr_zihpm_zifencei_zimop_zicond',
      );
      // As extensões desligadas ficam recolhidas.
      expect(find.byKey(const ValueKey('overview-ext-off')), findsOneWidget);
    });

    testWidgets('o atalho leva à aba Núcleo', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('overview-core-edit')));
      await tester.pumpAndSettle();
      expect(find.text('Extensões de memória'), findsOneWidget);
    });
  });

  group('mapa de memória', () {
    testWidgets('sem resolved.memories, o mapa sai do documento', (
      tester,
    ) async {
      answers['show'] = RunResult(
        0,
        showWith(withoutResolvedMemories),
        '',
      );
      await open(tester);
      for (final title in ['BOOT_MEMORY', 'Instruções', 'Dados']) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text('0x00000000'), findsWidgets);
      expect(find.text('Memória simulada na FPGA'), findsOneWidget);
      expect(find.text('Chip SDRAM da placa'), findsOneWidget);
      expect(find.text('tohost, fromhost, stdout e pilha'), findsOneWidget);
      expect(find.text('Cache de 512 B'), findsNWidgets(2));
      expect(find.text('No barramento'), findsNWidgets(2));
      expect(find.text('Blocos de RAM'), findsOneWidget);
      // O que fica entre as instruções e os dados não é um buraco.
      expect(find.textContaining('Sem memória ligada'), findsOneWidget);
      expect(find.textContaining('Buraco de'), findsNothing);
    });

    testWidgets('os termos do projeto: papéis, não FLASH nem RAM', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('FLASH'), findsNothing);
      expect(find.text('RAM'), findsNothing);
      expect(find.textContaining('memória 1'), findsNothing);
      expect(find.text('Memória de instruções'), findsOneWidget);
      expect(find.text('Memória de dados'), findsOneWidget);
    });

    testWidgets('várias memórias de dados e um buraco entre elas', (
      tester,
    ) async {
      answers['show'] = RunResult(0, showWith(twoDataMemories), '');
      await open(tester);
      expect(find.text('Dados 1'), findsOneWidget);
      expect(find.text('Dados 2'), findsOneWidget);
      expect(find.text('Chip SRAM da placa'), findsOneWidget);
      expect(
        find.textContaining('Buraco de 192 MB: lê zero e descarta escritas'),
        findsOneWidget,
      );
      // Só a Dados 1 guarda o tohost e a pilha.
      expect(find.text('tohost, fromhost, stdout e pilha'), findsOneWidget);
      // Em ordem crescente de endereço na tela.
      double top(String t) => tester.getTopLeft(find.text(t)).dy;
      expect(top('BOOT_MEMORY'), lessThan(top('Instruções')));
      expect(top('Instruções'), lessThan(top('Dados 1')));
      expect(top('Dados 1'), lessThan(top('Dados 2')));
    });

    testWidgets('o atalho leva à aba Memória', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('overview-map-edit')));
      await tester.pumpAndSettle();
      expect(find.text('Todos os campos de memória'), findsWidgets);
    });

    test('buildMemoryMap: ordem, buracos e fatos', () {
      final doc = fixtureJson('show')['data'] as Map<String, dynamic>;
      twoDataMemories(doc);
      final rows = buildMemoryMap(PlatformView(doc));
      expect(
        [
          for (final r in rows)
            switch (r) {
              MapBlock() => r.title,
              MapGap() => r.hole ? 'buraco' : 'livre',
            },
        ],
        ['BOOT_MEMORY', 'Instruções', 'livre', 'Dados 1', 'buraco', 'Dados 2'],
      );
      final data = rows.whereType<MapBlock>().firstWhere(
        (b) => b.title == 'Dados 1',
      );
      expect(data.base, 0x40000000);
      expect(data.last, 0x43FFFFFF);
      expect(data.height, 150);
    });

    test('buildMemoryMap sem memory no documento usa as faixas', () {
      final doc = fixtureJson('show')['data'] as Map<String, dynamic>;
      (doc['document'] as Map).remove('memory');
      final titles = buildMemoryMap(PlatformView(doc))
          .whereType<MapBlock>()
          .map((b) => b.title)
          .toList();
      expect(titles, ['BOOT_MEMORY', 'Instruções', 'Dados']);
    });

    test('humanBytes e memoryKindText', () {
      expect(humanBytes(4096), '4 KB');
      expect(humanBytes(64 << 20), '64 MB');
      expect(humanBytes(1 << 30), '1 GB');
      expect(humanBytes(1000), '1000 B');
      expect(humanBytes(1048448 * 1024), '1023,9 MB');
      expect(memoryKindText('onchip'), 'RAM interna do Core');
      expect(memoryKindText('flash'), 'Chip FLASH NOR da placa');
    });
  });

  group('periféricos', () {
    testWidgets('janelas por endereço e CLINT e PLIC à parte', (tester) async {
      await open(tester);
      expect(
        find.text('Controladores do sistema (CLINT e PLIC)'),
        findsOneWidget,
      );
      for (final name in ['UART', 'LEDS', 'CLINT', 'PLIC']) {
        expect(find.textContaining(name, findRichText: true), findsWidgets);
      }
      expect(find.text('0xE0000000'), findsOneWidget);
      final led = tester.getTopLeft(find.text('0x80002000')).dy;
      final uart = tester.getTopLeft(find.text('0xC0000000')).dy;
      expect(led, lessThan(uart));
    });
  });

  group('placa', () {
    testWidgets('recursos em tags, notas e pinos recolhidos', (tester) async {
      await open(tester);
      expect(find.text('Recursos da placa'), findsOneWidget);
      expect(find.text('cyclone-v · 5CEBA4F23C7'), findsOneWidget);
      expect(find.text('Serial (UART)'), findsNothing);
      expect(find.byType(Chip), findsWidgets);
      final notes = find.byKey(const ValueKey('overview-notes'));
      await reveal(tester, notes);
      expect(find.textContaining('Sem UART nem ponte'), findsNothing);
      expect(find.byKey(const ValueKey('pin-search')), findsNothing);
    });

    testWidgets('as notas abrem uma por linha', (tester) async {
      await open(tester);
      final notes = find.byKey(const ValueKey('overview-notes'));
      await reveal(tester, notes);
      await tester.tap(
        find.descendant(of: notes, matching: find.byType(ListTile)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Sem UART nem ponte'), findsOneWidget);
      expect(find.text('•'), findsWidgets);
    });

    testWidgets('os pinos têm busca e continuam só de leitura', (tester) async {
      await open(tester);
      final pins = find.byKey(const ValueKey('overview-pins'));
      await reveal(tester, pins);
      await tester.tap(
        find.descendant(of: pins, matching: find.byType(ListTile)),
      );
      await tester.pumpAndSettle();
      final total = tester
          .widget<Text>(find.byKey(const ValueKey('pin-count')))
          .data!;
      expect(total, matches(RegExp(r'^Mostrando (\d+) de \1$')));
      await tester.enterText(find.byKey(const ValueKey('pin-search')), 'clock');
      await tester.pumpAndSettle();
      final count = tester
          .widget<Text>(find.byKey(const ValueKey('pin-count')))
          .data!;
      expect(count, isNot(total));
      expect(find.text('CLOCK_50'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('pin-search')), 'zzzz');
      await tester.pumpAndSettle();
      expect(find.text('Nenhum pino encontrado.'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    });
  });

  group('janela', () {
    Future<void> noOverflow(WidgetTester tester, Size size) async {
      await open(tester, size: size);
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    testWidgets('larga: duas colunas', (tester) async {
      await open(tester, size: const Size(1400, 1800));
      final map = tester.getTopLeft(find.byKey(const ValueKey('overview-map')));
      final core = tester.getTopLeft(
        find.byKey(const ValueKey('overview-core')),
      );
      expect(core.dx, greaterThan(map.dx + 300));
      expect(core.dy, map.dy);
    });

    testWidgets('estreita: uma coluna', (tester) async {
      await open(tester, size: const Size(800, 1800));
      final map = tester.getTopLeft(find.byKey(const ValueKey('overview-map')));
      final core = tester.getTopLeft(
        find.byKey(const ValueKey('overview-core')),
      );
      expect(core.dx, map.dx);
      expect(core.dy, greaterThan(map.dy));
    });

    testWidgets('sem estouro numa janela estreita', (tester) async {
      await noOverflow(tester, const Size(800, 560));
    });

    testWidgets('sem estouro numa janela média', (tester) async {
      await noOverflow(tester, const Size(900, 700));
    });

    testWidgets('sem estouro numa janela larga', (tester) async {
      await noOverflow(tester, const Size(1600, 900));
    });

    testWidgets('nos temas claro e escuro', (tester) async {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        await open(tester, theme: insperTheme(brightness));
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('overview-map')), findsOneWidget);
      }
    });
  });

  testWidgets('projeto antigo: o aviso e o mapa continuam', (tester) async {
    await open(tester, legacy: true);
    expect(find.textContaining('Projeto no formato antigo'), findsOneWidget);
    expect(find.byKey(const ValueKey('overview-map')), findsOneWidget);
  });

  test('CheckSummary e tabForPath', () {
    final ok = CheckSummary.of(const [], passed: true);
    expect(ok.text, 'Passou na conferência');
    final warn = CheckSummary.of(const [
      Problem('warning', 'w', 'a'),
      Problem('warning', 'w', 'b'),
    ], passed: true);
    expect(warn.text, 'Passou com 2 avisos');
    final bad = CheckSummary.of(const [
      Problem('error', 'e', 'x', ['core', 'extensions']),
    ], passed: true);
    expect(bad.passed, isFalse);
    expect(bad.text, 'Não passou: 1 erro');
    expect(tabForPath(bad.firstPath)?.label, 'Núcleo');
    expect(tabForPath(const ['clocks'])?.label, 'Outros');
    expect(tabForPath(null), isNull);
  });
}
