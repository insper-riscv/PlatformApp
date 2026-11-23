import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/pages/editor_page.dart';
import 'package:platform_app/src/memory_model.dart';
import 'package:platform_app/src/software.dart';
import 'package:platform_app/src/tools.dart';

class RecordingRunner extends ToolsRunner {
  List<String>? command;
  List<String>? mounts;
  Map<String, String>? environment;
  String? language;
  int refreshes = 0;
  int hardwareRuns = 0;
  bool failRefresh = false;
  bool archiveWasPresent = false;

  @override
  Future<RunResult> runProgram(
    List<String> args, {
    String? cwd,
    List<String> mounts = const [],
    Map<String, String> environment = const {},
  }) async {
    command = args;
    this.mounts = mounts;
    this.environment = environment;
    if (args.contains('--sdk-source')) {
      final archive = File(args[3]);
      archiveWasPresent =
          archive.existsSync() && archive.readAsBytesSync().isNotEmpty;
    }
    return RunResult(0, '', '');
  }

  @override
  Future<RunResult> createSoftware(
    Project project,
    String language,
    Uint8List bundle,
  ) async {
    this.language = language;
    File(p.join(project.folder, 'rv32.toml'))
        .writeAsStringSync('[project]\nlanguage="$language"\n');
    return RunResult(0, '{}', '');
  }

  @override
  Future<RunResult> run(
    List<String> args, {
    String? cwd,
    List<String> mounts = const [],
  }) async {
    hardwareRuns++;
    return RunResult(0, 'hardware generated', '');
  }

  @override
  Future<RunResult> refreshSoftware(Project project) async {
    refreshes++;
    return failRefresh
        ? RunResult(1, '', 'managed source was edited')
        : RunResult(0, '', '');
  }
}

class DockerCommandRunner extends ToolsRunner {
  List<String>? args;
  List<String>? mounts;
  Map<String, String>? environment;
  bool archiveWasPresent = false;

  @override
  Future<RunResult> runProgram(
    List<String> command, {
    String? cwd,
    List<String> mounts = const [],
    Map<String, String> environment = const {},
  }) async {
    args = command;
    this.mounts = mounts;
    this.environment = environment;
    if (command.first == 'python3') {
      archiveWasPresent = File(command[3]).readAsBytesSync().length == 3;
    }
    return RunResult(0, '', '');
  }
}

void main() {
  test(
    'hardware-only keeps every CPU base, software requires supported ABI',
    () {
      for (final profile in ['rv32e', 'rv64i', 'rv64e']) {
        expect(
          softwareProfileProblem(SoftwareLanguage.hardware, profile),
          isNull,
        );
        expect(
          softwareProfileProblem(SoftwareLanguage.rust, profile),
          isNotNull,
        );
        expect(softwareProfileProblem(SoftwareLanguage.c, profile), isNotNull);
      }
      expect(softwareProfileProblem(SoftwareLanguage.rust, 'rv32i'), isNull);
      expect(
        softwareProfileProblem(SoftwareLanguage.c, 'rv32im_zicsr'),
        isNull,
      );
    },
  );

  test(
    'export passes paths with spaces as arguments and cleans temporary files',
    () async {
      final root = Directory.systemTemp.createTempSync('project with spaces ');
      addTearDown(() => root.deleteSync(recursive: true));
      final project = Project(
        root.path,
        'demo',
        'de10-lite',
        p.join(root.path, 'Insper-RISC-V'),
        p.join(root.path, 'Insper-RISC-V/src/my-board/platform.yaml'),
      );
      final runner = DockerCommandRunner();
      final result = await runner.createSoftware(
        project,
        'rust',
        Uint8List.fromList([1, 2, 3]),
      );
      expect(result.ok, isTrue);
      expect(runner.archiveWasPresent, isTrue);
      expect(
        runner.args,
        containsAllInOrder([
          '--platform',
          'src/my-board/platform.yaml',
          '--language',
          'rust',
        ]),
      );
      expect(runner.mounts, contains(project.folder));
      expect(File(runner.args![3]).existsSync(), isFalse);
      expect(
        (await runner.createSoftware(project, 'assembly', Uint8List(0))).ok,
        isFalse,
      );
    },
  );

  test(
    'hardware creation uses the bundled SDK and keeps arguments separate',
    () async {
      final runner = DockerCommandRunner();
      final result = await runner.createHardware(
        '/project with spaces',
        '/project with spaces/Insper-RISC-V',
        ['new-project', '--new', 'My Project', '--no-generate'],
        Uint8List.fromList([1, 2, 3]),
      );
      expect(result.ok, isTrue);
      expect(
        runner.args,
        containsAllInOrder([
          'hardware',
          '--project-root',
          '/project with spaces',
          '--hardware-root',
          '/project with spaces/Insper-RISC-V',
          '--',
          'new-project',
          '--new',
          'My Project',
        ]),
      );
      expect(File(runner.args![3]).existsSync(), isFalse);
    },
  );

  test('the editor and pinned Tools prefer the same canonical board map', () {
    final root = Directory.systemTemp.createTempSync('canonical-platform');
    addTearDown(() => root.deleteSync(recursive: true));
    final data = File('test/fixtures/de0-cv.platform.yaml').readAsStringSync();
    for (final family in ['periph-examples', 'cyclone-v']) {
      final folder = Directory(p.join(root.path, 'src', family, 'de0-cv'))
        ..createSync(recursive: true);
      File(p.join(folder.path, 'platform.yaml')).writeAsStringSync(data);
    }
    expect(MemoryModel.forBoard(root.path, 'de0-cv'), isNotNull);
  });

  test(
    'refresh invokes the project embedded SDK rather than a global checkout',
    () async {
      final runner = DockerCommandRunner();
      final project = Project(
        '/projects/demo',
        'demo',
        'de10-lite',
        '/projects/demo/Insper-RISC-V',
        '/projects/demo/Insper-RISC-V/src/demo/platform.yaml',
      );
      await runner.refreshSoftware(project);
      expect(runner.args, [
        'bash',
        '/projects/demo/Insper-RISC-V/scripts/rv32-project',
        '--project',
        '/projects/demo',
        'drivers',
      ]);
      expect(
        runner.environment!['UV_PROJECT_ENVIRONMENT'],
        startsWith('/tmp/'),
      );
    },
  );

  testWidgets(
    'new-project language picker preserves hardware-only as an option',
    (tester) async {
      SoftwareLanguage selected = SoftwareLanguage.hardware;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SoftwareLanguagePicker(
              value: selected,
              onChanged: (value) => selected = value,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('software-language')));
      await tester.pumpAndSettle();
      expect(find.text('Somente hardware'), findsWidgets);
      expect(find.text('C'), findsOneWidget);
      expect(find.text('Rust'), findsOneWidget);
      await tester.tap(find.text('Rust').last);
      await tester.pumpAndSettle();
      expect(selected, SoftwareLanguage.rust);
    },
  );

  Future<Project> fixture(WidgetTester tester, {bool software = false}) async {
    final root = Directory.systemTemp.createTempSync('platformapp-editor-');
    addTearDown(() => root.deleteSync(recursive: true));
    final repo = Directory(p.join(root.path, 'Insper-RISC-V'))..createSync();
    final platform = File(p.join(repo.path, 'platform.yaml'));
    platform.writeAsStringSync(
      File('test/fixtures/de0-cv.platform.yaml').readAsStringSync(),
    );
    if (software) {
      File(p.join(root.path, 'rv32.toml'))
          .writeAsStringSync('[project]\nlanguage="rust"\n');
    }
    tester.view.resetPhysicalSize();
    await tester.binding.setSurfaceSize(const Size(1300, 950));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    return Project(root.path, 'demo', 'de0-cv', repo.path, platform.path);
  }

  testWidgets(
    'existing hardware project can add Rust and exposes VS Code/refresh actions',
    (tester) async {
      final project = await fixture(tester);
      final runner = RecordingRunner();
      await tester.pumpWidget(
        MaterialApp(
          home: EditorPage(project: project, runner: runner),
        ),
      );
      await tester.tap(find.text('Software'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('software-language')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rust').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Criar aplicação e drivers'));
      await tester.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(runner.language, 'rust');
      expect(find.text('Abrir no VS Code'), findsOneWidget);
      expect(find.text('Atualizar drivers'), findsOneWidget);
    },
  );

  testWidgets('generating hardware refreshes drivers but checking does not', (
    tester,
  ) async {
    final project = await fixture(tester, software: true);
    final runner = RecordingRunner();
    await tester.pumpWidget(
      MaterialApp(
        home: EditorPage(project: project, runner: runner),
      ),
    );
    await tester.tap(find.widgetWithText(Tab, 'Gerar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Conferir'));
    await tester.pumpAndSettle();
    expect(runner.refreshes, 0);
    await tester.tap(find.widgetWithText(FilledButton, 'Gerar'));
    await tester.pumpAndSettle();
    expect(runner.hardwareRuns, 2);
    expect(runner.refreshes, 1);
    expect(
      find.textContaining('Drivers da aplicação atualizados.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'driver refresh errors remain visible instead of reporting success',
    (tester) async {
      final project = await fixture(tester, software: true);
      final runner = RecordingRunner()..failRefresh = true;
      await tester.pumpWidget(
        MaterialApp(
          home: EditorPage(project: project, runner: runner),
        ),
      );
      await tester.tap(find.text('Software'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Atualizar drivers'));
      await tester.pumpAndSettle();
      expect(find.textContaining('managed source was edited'), findsWidgets);
    },
  );
}
