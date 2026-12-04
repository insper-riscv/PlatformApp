import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/pages/editor_page.dart';
import 'package:platform_app/src/pages/migrate_page.dart';
import 'package:platform_app/src/project.dart';
import 'package:platform_app/src/tools/models.dart';
import 'package:platform_app/src/tools/runner.dart';
import 'package:platform_app/src/widgets/migration.dart';

import 'support.dart';

void main() {
  late Directory root;
  late Project project;
  late FakeRunner runner;

  /// A fixture do `describe` e a do `show` que o teste quer.
  late String describe;
  late String show;

  setUp(() {
    root = tempDir(addTearDown);
    final folder = Directory(p.join(root.path, 'meu-projeto'))..createSync();
    project = makeProject(folder);
    describe = 'describe_migrate';
    show = 'show';
    runner = FakeRunner((call, _, _) {
      final command = call.command;
      if (command.contains('migrate')) {
        if (command.contains('--dry-run')) return fixtureResult('migrate_dry');
        final to = Directory(command[command.indexOf('--to') + 1])
          ..createSync();
        makeProject(to);
        show = 'show_migration';
        return fixtureResult('migrate');
      }
      if (command.contains('describe')) {
        if (describe != 'without_migrate') return fixtureResult(describe);
        final json = fixtureJson('describe');
        (json['data'] as Map).remove('features');
        return RunResult(0, jsonEncode(json), '');
      }
      if (command.contains('show')) return fixtureResult(show);
      return fixtureResult(fixtureFor(command));
    });
  });

  Future<void> open(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1300, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: EditorPage(project: project, api: fakeApi(runner, root)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  Iterable<Call> calls(String word) =>
      runner.calls.where((c) => c.command.contains(word));

  const migrate = ValueKey('action-migrate');

  Future<void> chooseNano(WidgetTester tester) async {
    await press(tester, migrate);
    expect(find.byType(MigratePage), findsOneWidget);
    await press(tester, const ValueKey('migrate-board'));
    await tester.tap(find.text('Terasic DE0-Nano').last);
    await tester.pumpAndSettle();
  }

  testWidgets('um Tools sem o migrador não mostra a ação', (tester) async {
    describe = 'without_migrate';
    await open(tester);
    expect(find.byKey(migrate), findsNothing);
  });

  testWidgets('analisa antes, cria e abre o projeto com as pendências', (
    tester,
  ) async {
    await open(tester);
    await chooseNano(tester);
    final to = p.join(root.path, 'meu-projeto-de0-nano');
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('migrate-create')))
          .onPressed,
      isNull,
    );
    await press(tester, const ValueKey('migrate-analyze'));
    final dry = calls('migrate').single;
    expect(dry.command, containsAll(['--dry-run', '--to', to]));
    expect(dry.readOnlyMounts, [project.folder]);
    expect(dry.mounts, contains(root.path));
    expect(dry.mounts, isNot(contains(project.folder)));
    expect(find.byType(MigrationReport), findsOneWidget);
    await press(tester, const ValueKey('migrate-create'));
    expect(calls('migrate').last.command, isNot(contains('--dry-run')));
    expect(find.byType(MigratePage), findsNothing);
    expect(find.byType(PendingList), findsOneWidget);
    expect(
      find.byKey(const ValueKey('pending-peripheral_missing:peripherals.HEX')),
      findsOneWidget,
    );
  });

  testWidgets('uma pasta que já existe é recusada antes do Tools', (
    tester,
  ) async {
    Directory(p.join(root.path, 'meu-projeto-de0-nano')).createSync();
    await open(tester);
    await chooseNano(tester);
    expect(find.textContaining('Já existe'), findsOneWidget);
    expect(calls('migrate'), isEmpty);
  });

  testWidgets('uma opção vai no apply, com o nome da pendência', (
    tester,
  ) async {
    show = 'show_migration';
    await open(tester);
    await press(
      tester,
      const ValueKey('resolve-memory_size:memory.data.0.size-half'),
    );
    final sent = calls('apply').single.json;
    expect(sent['resolve'], ['memory_size:memory.data.0.size']);
    expect(sent['changes'], [
      {
        'op': 'set',
        'path': ['memory', 'data', 0, 'size'],
        'value': '16M',
      },
    ]);
  });

  testWidgets('os avisos são dados por vistos de uma vez, e há o atalho', (
    tester,
  ) async {
    show = 'show_migration';
    await open(tester);
    await press(tester, const ValueKey('dismiss-notes'));
    expect(calls('apply').single.json['resolve'], [
      'peripheral_width:peripherals.LEDR.width',
      'workspace_files',
    ]);
    await press(
      tester,
      const ValueKey('go-memory_size:memory.instructions.0.size'),
    );
    expect(find.byType(PendingList), findsNothing);
  });

  test('a aba de cada pendência sai do caminho dela', () {
    MigrationTab? of(List<Object>? path, [String code = 'x']) =>
        migrationTab(MigrationItem({'code': code, 'path': path}));
    expect(of(['memory', 'data', 0, 'size']), MigrationTab.memory);
    expect(of(['peripherals', 'SD']), MigrationTab.peripherals);
    expect(of(['console']), MigrationTab.peripherals);
    expect(of(['io', 'video']), MigrationTab.others);
    expect(of(['core']), MigrationTab.core);
    expect(of(null, 'app_drivers'), MigrationTab.software);
    expect(of(null), isNull);
  });

  test('as respostas do Tools são lidas', () {
    final result = MigrationResult(fixtureData('migrate'));
    expect(result.board, 'de0-nano');
    expect(result.generated, isFalse);
    expect(result.pending, hasLength(6));
    expect(result.pending.where((i) => i.blocking), hasLength(4));
    final view = PlatformView(fixtureData('show_migration'));
    expect(view.migratedFrom, 'de0-cv');
    expect(view.pending, hasLength(6));
    expect(jsonEncode(view.pending.first.options.first.value), '{}');
  });
}
