/// Leva o projeto aberto para outra placa: escolhe a placa e a pasta, mostra o
/// relatório do `project migrate --dry-run` e só então cria. O original não é
/// escrito. Devolve o projeto novo a quem abriu a página.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../project.dart';
import '../tools/api.dart';
import '../tools/envelope.dart';
import '../tools/models.dart';
import '../tools/runner.dart';
import '../widgets/migration.dart';
import '../widgets/panels.dart';

class MigratePage extends StatefulWidget {
  const MigratePage({super.key, required this.project, required this.api});

  final Project project;
  final ToolsApi api;

  @override
  State<MigratePage> createState() => _MigratePageState();
}

class _MigratePageState extends State<MigratePage> {
  final _folder = TextEditingController();
  final List<String> _log = [];
  List<BoardInfo> _boards = const [];
  List<Problem> _problems = const [];
  String? _board;
  String _status = '';
  CancelToken? _cancel;

  /// O relatório da placa e da pasta escolhidas; some quando elas mudam.
  MigrationResult? _report;

  /// A pasta que a página propôs, para acompanhar a troca de placa.
  String _proposed = '';

  bool get _busy => _cancel != null;
  String get _to => _folder.text.trim();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _list());
  }

  @override
  void dispose() {
    _cancel?.cancel();
    _folder.dispose();
    super.dispose();
  }

  Future<void> _run(
    String label,
    Future<void> Function(Operation) action,
  ) async {
    if (_busy || !mounted) return;
    final cancel = CancelToken();
    setState(() {
      _cancel = cancel;
      _status = '$label…';
      _problems = const [];
      _log.clear();
    });
    try {
      await action(
        Operation(
          cancel: cancel,
          onLog: (line) {
            if (mounted) setState(() => _log.add(line));
          },
        ),
      );
      if (_status == '$label…') _status = '';
    } on ToolsError catch (e) {
      _status = '$label: ${e.message}';
      _problems = e.problems;
    } on Exception catch (e) {
      _status = '$label: $e';
    }
    if (mounted) setState(() => _cancel = null);
  }

  /// As placas da base do app, de onde o projeto novo é copiado.
  Future<void> _list() => _run('Consultando as placas', (operation) async {
    final answer = await widget.api.describe(operation: operation);
    _boards = [
      for (final board in answer.value.boards)
        if (board.name != widget.project.board) board,
    ];
  });

  void _choose(String? board) {
    setState(() {
      _board = board;
      _report = null;
      if (_to.isEmpty || _to == _proposed) {
        final folder = widget.project.folder;
        _proposed = p.join(p.dirname(folder), '${p.basename(folder)}-$board');
        _folder.text = _proposed;
      }
    });
  }

  Future<void> _pick() async {
    final parent = await FilePicker.getDirectoryPath(
      dialogTitle: 'Onde criar o projeto novo',
    );
    if (parent == null || !mounted) return;
    final name = '${p.basename(widget.project.folder)}-${_board ?? 'nova'}';
    setState(() {
      _folder.text = _proposed = p.join(parent, name);
      _report = null;
    });
  }

  /// Por que não dá para pedir ao Tools, ou null.
  String? get _missing {
    if (_board == null) return 'Escolha a placa.';
    if (!p.isAbsolute(_to)) return 'Escreva o caminho completo da pasta nova.';
    // Sem a pasta de cima, o Docker a criaria como root.
    if (!Directory(p.dirname(_to)).existsSync()) {
      return 'A pasta ${p.dirname(_to)} não existe.';
    }
    if (p.equals(_to, widget.project.folder) ||
        p.isWithin(widget.project.folder, _to)) {
      return 'O projeto novo fica fora da pasta do original.';
    }
    if (FileSystemEntity.typeSync(_to) != FileSystemEntityType.notFound) {
      return 'Já existe $_to.';
    }
    return null;
  }

  Future<void> _analyze() => _run('Analisando', (operation) async {
    _report = null;
    final answer = await widget.api.migrate(
      widget.project,
      board: _board!,
      to: _to,
      dryRun: true,
      operation: operation,
    );
    _report = answer.value;
    _problems = answer.problems;
    _status = 'Nada foi gravado. Confira o relatório e crie o projeto.';
  });

  Future<void> _create() async {
    Project? created;
    await _run('Criando o projeto', (operation) async {
      final to = _to;
      try {
        await widget.api.migrate(
          widget.project,
          board: _board!,
          to: to,
          operation: operation,
        );
      } on ToolsError catch (e) {
        // A geração falha depois de o projeto existir: ele é aberto.
        if (e.code != 'generation_failed') rethrow;
      }
      created = Project.open(to);
    });
    if (created != null && mounted) Navigator.pop(context, created);
  }

  @override
  Widget build(BuildContext context) {
    final missing = _missing;
    final report = _report;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Migrar para outra placa')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Cria um projeto novo para a outra placa a partir de '
              '${widget.project.name} (${widget.project.board}). O original '
              'não é alterado.',
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: const ValueKey('migrate-board'),
              initialValue: _board,
              decoration: const InputDecoration(labelText: 'Placa nova'),
              items: [
                for (final board in _boards)
                  DropdownMenuItem(value: board.name, child: Text(board.title)),
              ],
              onChanged: _busy ? null : _choose,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('migrate-folder'),
                    controller: _folder,
                    enabled: !_busy,
                    decoration: const InputDecoration(
                      labelText: 'Pasta do projeto novo',
                    ),
                    onChanged: (_) => setState(() => _report = null),
                  ),
                ),
                IconButton(
                  tooltip: 'Escolher onde criar',
                  onPressed: _busy ? null : _pick,
                  icon: const Icon(Icons.folder_open),
                ),
              ],
            ),
            if (_board != null && missing != null)
              Text(
                missing,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  key: const ValueKey('migrate-analyze'),
                  onPressed: _busy || missing != null ? null : _analyze,
                  child: const Text('Analisar'),
                ),
                FilledButton(
                  key: const ValueKey('migrate-create'),
                  onPressed: _busy || missing != null || report == null
                      ? null
                      : _create,
                  child: const Text('Criar o projeto'),
                ),
              ],
            ),
            OperationPanel(
              running: _busy,
              lines: _log,
              status: _status,
              onCancel: _cancel?.cancel,
              height: 80,
            ),
            ProblemList(problems: _problems),
            if (report != null) ...[
              const SizedBox(height: 12),
              MigrationReport(result: report),
            ],
          ],
        ),
      ),
    );
  }
}
