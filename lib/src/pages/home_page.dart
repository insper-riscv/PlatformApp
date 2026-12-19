import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../libraries.dart';
import '../memory_types.dart';
import '../forced_choices.dart';
import '../required_extensions.dart';
import '../widgets/core_settings_form.dart';
import '../project.dart';
import '../project_create.dart';
import '../software.dart';
import '../tools/api.dart';
import '../tools/envelope.dart';
import '../tools/models.dart';
import '../tools/runner.dart';
import '../widgets/board_tags.dart';
import '../widgets/columns.dart';
import '../widgets/core_picker.dart';
import '../widgets/forced_dialog.dart';
import '../widgets/libraries_progress.dart';
import '../widgets/memory_form.dart';
import '../widgets/panels.dart';
import '../widgets/peripherals_form.dart';
import 'editor_page.dart';
import 'settings_page.dart';

enum _Mode { create, open }

/// As páginas da criação de um projeto, na ordem.
const _stepTitles = ['Início', 'Core', 'Memória', 'Periféricos'];

const _targetLabels = {
  'fpga': 'Placa FPGA',
  'simulation': 'Simulação',
  'asic': 'ASIC',
};

/// Tela inicial: criar um projeto novo ou abrir um existente. No canto
/// superior direito ficam o tema claro/escuro e as configurações.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.state});

  final AppState state;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final _projects = TextEditingController(text: _s.settings.projects);
  final _openPath = TextEditingController();
  final _name = TextEditingController();

  _Mode _mode = _Mode.create;
  int _step = 0;
  String _target = 'fpga';
  String? _board;
  final _languages = <SoftwareLanguage>{SoftwareLanguage.c};

  /// O projeto em montagem, depois da primeira página, e as escolhas da
  /// primeira página que o criaram.
  ProjectDraft? _draft;
  String? _draftKey;
  List<PinInfo> _pins = const [];

  CancelToken? _cancel;

  /// As bibliotecas C e C++ do projeto novo estão sendo geradas.
  bool _generatingLibraries = false;
  final List<String> _log = [];
  String _status = '';
  List<Problem> _problems = const [];

  AppState get _s => widget.state;
  bool get _working => _cancel != null;

  @override
  void dispose() {
    _dropDraft();
    for (final c in [_projects, _openPath, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  void _dropDraft() {
    final draft = _draft;
    if (draft == null) return;
    _s.runner.work.cleanups.remove(draft.discard);
    draft.discard();
    _draft = null;
    _draftKey = null;
  }

  Future<void> _pick(TextEditingController c) async {
    final dir = await FilePicker.getDirectoryPath(
      dialogTitle: 'Escolher pasta',
    );
    if (dir == null) return;
    setState(() => c.text = dir);
    if (c == _projects) await _s.setProjects(dir);
  }

  /// O que falta na primeira página, ou null quando ela está completa.
  String? _startProblem(BaseDescription d) {
    final target = d.target(_target);
    if (target == null || !target.available) {
      return 'O alvo escolhido não está disponível nesta versão do Tools.';
    }
    if (_name.text.trim().isEmpty) return 'Dê um nome ao projeto.';
    if (target.needsBoard && d.board(_board) == null) return 'Escolha a placa.';
    if (_projects.text.trim().isEmpty) {
      return 'Escolha a pasta onde o projeto será criado.';
    }
    return null;
  }

  /// O que, na primeira página, pede um rascunho novo quando muda.
  String get _key => [
    _name.text.trim(),
    _target,
    _board,
    _projects.text.trim(),
    _languages.isNotEmpty,
  ].join('|');

  /// Muda de página. Ao sair da primeira, o Tools cria o rascunho.
  Future<void> _goTo(BaseDescription d, int step) async {
    final problem = step > 0 ? _startProblem(d) : null;
    setState(() {
      _status = problem ?? '';
      _problems = const [];
      _log.clear();
      if (problem != null) _step = 0;
    });
    if (problem != null) return;
    if (step > 0 && (_draft == null || _draftKey != _key)) {
      if (!await _startDraft(d)) return;
    }
    setState(() => _step = step);
  }

  Future<bool> _startDraft(BaseDescription d) async {
    _dropDraft();
    await _s.setProjects(_projects.text.trim());
    final target = d.target(_target)!;
    final key = _key;
    return _run('Preparando o projeto', (operation) async {
      final draft = await ProjectDraft.start(
        _s.api,
        {
          'name': _name.text.trim(),
          'target': _target,
          if (target.needsBoard) 'board': _board,
          'software': _languages.isNotEmpty,
        },
        _s.settings.projects,
        operation: operation,
      );
      if (!mounted) {
        draft.discard();
        return;
      }
      _s.runner.work.cleanups.add(draft.discard);
      // Um projeto novo começa só com a base: nenhuma extensão ligada.
      if (draft.pending.current['core'] is Map) {
        draft.pending.set(['core', 'extensions'], <String>[]);
      }
      // A memória começa no Core, em blocos de RAM, com as caches desligadas.
      final board = d.board(_board);
      if (target.needsBoard && board != null) {
        applyNewProjectDefaults(
          draft.pending,
          boardWithChipSizes(board, draft.project.chipsFolder),
        );
      }
      _draft = draft;
      _draftKey = key;
      _pins = const [];
      if (!target.needsBoard) return;
      // Os pinos são só para mostrar: sem eles a página continua.
      try {
        final answer = await _s.api.describe(
          project: draft.project,
          board: _board,
          operation: operation,
        );
        _pins = answer.value.board(_board)?.pins ?? const [];
      } on ToolsError {
        _pins = const [];
      }
    });
  }

  /// Roda uma operação da criação, com a saída ao vivo e os achados.
  Future<bool> _run(
    String label,
    Future<void> Function(Operation) action,
  ) async {
    final cancel = CancelToken();
    setState(() {
      _cancel = cancel;
      _log.clear();
      _problems = const [];
      _status = '$label…';
    });
    var ok = false;
    try {
      await action(
        Operation(
          cancel: cancel,
          onLog: (line) {
            if (mounted) setState(() => _log.add(line));
          },
        ),
      );
      ok = true;
      if (_status == '$label…') _status = '';
    } on ToolsError catch (e) {
      _status = e.message;
      _problems = e.problems;
    } on Exception catch (e) {
      _status = '$e';
    }
    if (mounted) {
      setState(() {
        _cancel = null;
        _generatingLibraries = false;
      });
    }
    return ok && mounted;
  }

  void _fail(String text) => setState(() {
    _status = text;
    _problems = const [];
  });

  /// Confere as escolhas no Tools sem gravar.
  Future<void> _check() => _run('Conferindo', (operation) async {
    final draft = _draft!;
    final answer = await _s.api.apply(
      draft.project,
      draft.pending.changes,
      revision: draft.view.revision,
      dryRun: true,
      operation: operation,
    );
    _problems = answer.problems;
    _status = answer.problems.isEmpty
        ? 'Nenhum problema encontrado.'
        : 'Veja os achados abaixo.';
  });

  Future<void> _create(BaseDescription d) async {
    final problem = _startProblem(d);
    if (problem != null) return _fail(problem);
    if (_draft == null || _draftKey != _key) {
      if (!await _startDraft(d)) return;
    }
    final draft = _draft!;
    CreatedProject? made;
    await _run('Criando o projeto', (operation) async {
      made = await draft.finish(
        _s.api,
        _s.settings.projects,
        operation: operation,
      );
      _s.runner.work.cleanups.remove(draft.discard);
      _draft = null;
      _draftKey = null;
      _step = 0;
      final failed = await _createApplications(made!.folder, operation);
      final libraries = await _libraries(made!.folder, operation);
      if (libraries.failed) failed.add(libraries.message);
      _status = made!.generationError == null
          ? 'Projeto criado em ${made!.folder}.'
          : 'O projeto ficou em ${made!.folder}, mas a geração falhou: ${made!.generationError!.message}';
      _problems = made!.problems;
      if (failed.isNotEmpty) {
        _status = '$_status\n${failed.join('\n')}';
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(failed.join('\n'))));
        }
      }
    });
    if (made != null && mounted) {
      setState(() {});
      _openFolder(made!.folder);
    }
  }

  /// Gera as bibliotecas C e C++ do projeto novo, se ele tem aplicação e nem
  /// a imagem nem o cache as têm.
  Future<LibrariesOutcome> _libraries(String folder, Operation operation) {
    if (_languages.isEmpty) {
      return Future.value(const LibrariesOutcome(LibrariesState.notNeeded));
    }
    return ProjectLibraries(_s.runner).ensure(
      Project.open(folder),
      operation: operation,
      onGenerating: () {
        if (!mounted) return;
        setState(() {
          _generatingLibraries = true;
          _status = 'Gerando as bibliotecas C e C++ deste núcleo…';
        });
      },
    );
  }

  /// Cria a aplicação de cada linguagem marcada; devolve o que falhou.
  Future<List<String>> _createApplications(
    String folder,
    Operation operation,
  ) async {
    final failed = <String>[];
    if (_languages.isEmpty) return failed;
    final project = Project.open(folder);
    final sdk = SoftwareSdk(_s.runner);
    for (final language in SoftwareLanguage.values) {
      if (!_languages.contains(language)) continue;
      final result = await sdk.create(project, language, operation: operation);
      if (!result.ok) {
        final reason = '${result.out}${result.err}'.trim();
        failed.add('A aplicação ${language.label} não foi criada: $reason');
      }
    }
    return failed;
  }

  void _openFolder(String folder) {
    try {
      final project = Project.open(folder);
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => EditorPage(project: project, api: _s.api),
        ),
      );
    } on Exception catch (e) {
      setState(
        () => _status =
            'Não foi possível abrir: ${e is FormatException ? e.message : e}',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _s,
      builder: (context, _) {
        final dark = Theme.of(context).brightness == Brightness.dark;
        return Scaffold(
          appBar: AppBar(
            title: const Text('PlatformApp'),
            actions: [
              IconButton(
                tooltip: dark ? 'Usar tema claro' : 'Usar tema escuro',
                icon: Icon(dark ? Icons.light_mode : Icons.dark_mode),
                onPressed: () =>
                    _s.setTheme(dark ? ThemeMode.light : ThemeMode.dark),
              ),
              IconButton(
                tooltip: 'Configurações',
                icon: Badge(
                  isLabelVisible: _s.baseOutdated || _s.imageOutdated,
                  child: const Icon(Icons.settings),
                ),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SettingsPage(state: _s),
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: Center(
            child: ConstrainedBox(
              // A criação usa colunas numa janela larga.
              constraints: BoxConstraints(
                maxWidth: _mode == _Mode.create ? 1800 : 860,
              ),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Center(
                    child: SegmentedButton<_Mode>(
                      segments: const [
                        ButtonSegment(
                          value: _Mode.create,
                          label: Text('Criar projeto'),
                          icon: Icon(Icons.add),
                        ),
                        ButtonSegment(
                          value: _Mode.open,
                          label: Text('Abrir existente'),
                          icon: Icon(Icons.folder_open),
                        ),
                      ],
                      selected: {_mode},
                      onSelectionChanged: _working
                          ? null
                          : (v) => setState(() {
                              _mode = v.first;
                              _status = '';
                            }),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_mode == _Mode.create)
                    ..._createForm(context)
                  else
                    ..._openForm(),
                  const SizedBox(height: 12),
                  ProblemList(problems: _problems),
                  OperationPanel(
                    running: _working,
                    lines: _log,
                    status: _status,
                    onCancel: _cancel?.cancel,
                    progress: _generatingLibraries
                        ? const LibrariesProgress()
                        : null,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _openForm() => [
    _folderField(_openPath, 'Pasta do projeto'),
    const SizedBox(height: 12),
    Align(
      alignment: Alignment.centerRight,
      child: FilledButton(
        onPressed: () => _openFolder(_openPath.text.trim()),
        child: const Text('Abrir'),
      ),
    ),
  ];

  Widget _folderField(TextEditingController c, String label) => Row(
    children: [
      Expanded(
        child: TextField(
          controller: c,
          decoration: InputDecoration(labelText: label),
        ),
      ),
      const SizedBox(width: 8),
      OutlinedButton(onPressed: () => _pick(c), child: const Text('Escolher')),
    ],
  );

  /// Enquanto a base não foi descrita, não há o que escolher.
  List<Widget> _waitingBase() => [
    Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Para criar um projeto o app precisa da imagem dev_tools e da cópia '
              'local da base.',
            ),
            if (_s.imageBusy) ...[
              const SizedBox(height: 8),
              Text(_s.imageMessage),
              LinearProgressIndicator(value: _s.imageProgress),
              Text(_s.imageProgressText),
            ],
            OperationPanel(
              running: _s.busy,
              lines: _s.log,
              status: _s.message,
              onCancel: _s.cancel,
            ),
            if (!_s.busy && !_s.imageBusy)
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: _s.ensureBase,
                  child: const Text('Preparar a base'),
                ),
              ),
          ],
        ),
      ),
    ),
  ];

  List<Widget> _createForm(BuildContext context) {
    final d = _s.description;
    if (d == null) return _waitingBase();
    final theme = Theme.of(context);
    final target = d.target(_target);
    final board = target?.needsBoard ?? false ? d.board(_board) : null;
    final draft = _draft;
    void announce(List<Forced> forced) {
      if (forced.isNotEmpty && mounted) showForcedDialog(context, forced);
    }

    void changed() {
      // O que a memória pede do núcleo (Zifencei, AccessFaults) é ligado sozinho.
      final forced = draft == null
          ? const <Forced>[]
          : syncRequiredExtensions(draft.pending);
      setState(() {});
      announce(forced);
    }

    Widget title(String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(text, style: theme.textTheme.titleMedium),
    );

    List<Widget> choices() => [
      TextField(
        key: const ValueKey('project-name'),
        controller: _name,
        decoration: const InputDecoration(
          labelText: 'Nome do projeto',
          helperText: 'O Tools deriva daqui o nome da pasta e da plataforma.',
        ),
      ),
      const SizedBox(height: 12),
      _folderField(_projects, 'Criar dentro de'),
      title('Alvo'),
      Wrap(
        spacing: 8,
        children: [
          for (final t in d.targets)
            ChoiceChip(
              key: ValueKey('target-${t.name}'),
              label: Text(
                '${_targetLabels[t.name] ?? t.name}${t.available ? '' : ' (indisponível nesta versão)'}',
              ),
              selected: _target == t.name,
              onSelected: t.available
                  ? (_) => setState(() => _target = t.name)
                  : null,
            ),
        ],
      ),
      title('Preparar a compilação em'),
      Wrap(
        spacing: 8,
        children: [
          for (final language in SoftwareLanguage.values)
            FilterChip(
              key: ValueKey('language-${language.argument}'),
              label: Text(language.label),
              selected: _languages.contains(language),
              onSelected: (on) => setState(
                () =>
                    on ? _languages.add(language) : _languages.remove(language),
              ),
            ),
        ],
      ),
      // A placa fica por último: as etiquetas dela ocupam o resto da página.
      if (target?.needsBoard ?? false) ...[
        title('Placa'),
        DropdownButtonFormField<String>(
          key: const ValueKey('board'),
          initialValue: board?.name,
          decoration: const InputDecoration(labelText: 'Placa'),
          items: [
            for (final b in d.boards)
              DropdownMenuItem(value: b.name, child: Text(b.title)),
          ],
          onChanged: (v) => setState(() => _board = v),
        ),
      ],
    ];

    List<Widget> start() => [
      if (_s.baseOutdated || _s.busy) _outdatedBase(),
      // Numa janela larga o que a placa tem fica ao lado das escolhas.
      SideBySide(
        left: choices(),
        right: [if (board != null) BoardTags(board: board)],
      ),
    ];

    List<Widget> core() {
      final document = draft!.pending.current['core'];
      final current = coreFromDefaults(document);
      if (current == null) {
        return [const Text('A plataforma não tem a seção core.')];
      }
      return [
        CorePicker(
          profiles: d.profiles,
          base: current.base,
          selected: current.selected,
          required: requiredExtensions(draft.pending.current),
          onForced: announce,
          onChanged: (base, selected) {
            draft.pending
              ..set(['core', 'xlen'], int.parse(base.substring(2, 4)))
              ..set(['core', 'base'], base.substring(4).toUpperCase())
              ..set([
                'core',
                'extensions',
              ], coreExtensions(d.profiles, selected));
            changed();
          },
        ),
        CoreSettingsForm(
          profiles: d.profiles,
          pending: draft.pending,
          onChanged: changed,
          onForced: announce,
        ),
      ];
    }

    List<Widget> memory() => [
      MemoryForm(
        key: ObjectKey(draft),
        pending: draft!.pending,
        onChanged: changed,
        hasBoard: target?.needsBoard ?? false,
        board: board == null
            ? null
            : boardWithChipSizes(board, draft.project.chipsFolder),
        hasDecoder: draft.project.hasRangeDecoder,
        lutStorage: d.lutStorage,
        onchipLutStorage: d.onchipLutStorage,
        bootLutStorage: d.bootLutStorage,
        onchipWithBus: d.onchipFirstWithBus,
        freeDataBase: d.dataFreeBase,
        bankStep: d.bankStepBytes,
        resolved: draft.view,
      ),
    ];

    List<Widget> peripherals() => [
      PeripheralsForm(
        key: ObjectKey(draft),
        pending: draft!.pending,
        onChanged: changed,
        offers: board?.peripherals ?? target?.peripherals ?? const [],
        kinds: d.kinds,
        board: board,
        pins: _pins,
        pinChoice: d.peripheralPins,
        resolved: {for (final r in draft.view.peripherals) r.name: r},
      ),
      if (board?.uartPins ?? false) ...[
        title('Console'),
        DropdownButtonFormField<String>(
          key: const ValueKey('console'),
          initialValue: '${draft.pending.current['console'] ?? 'jtag'}',
          items: const [
            DropdownMenuItem(value: 'jtag', child: Text('JTAG (sem pinos)')),
            DropdownMenuItem(
              value: 'pinos',
              child: Text('UART nos pinos da placa'),
            ),
          ],
          onChanged: (v) {
            draft.pending.set(['console'], v);
            changed();
          },
        ),
      ],
      const SizedBox(height: 16),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          key: const ValueKey('check-draft'),
          onPressed: _working ? null : _check,
          icon: const Icon(Icons.fact_check_outlined),
          label: const Text('Conferir'),
        ),
      ),
    ];

    final last = _step == _stepTitles.length - 1;
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (i, name) in _stepTitles.indexed)
            ChoiceChip(
              key: ValueKey('step-$i'),
              label: Text('${i + 1}  $name'),
              selected: i == _step,
              onSelected: _working ? null : (_) => _goTo(d, i),
            ),
        ],
      ),
      const SizedBox(height: 8),
      ...switch (draft == null ? 0 : _step) {
        0 => start(),
        1 => core(),
        2 => memory(),
        _ => peripherals(),
      },
      if (_s.describeProblems.isNotEmpty)
        ProblemList(problems: _s.describeProblems),
      const SizedBox(height: 16),
      Row(
        children: [
          if (_step > 0)
            OutlinedButton(
              key: const ValueKey('previous-step'),
              onPressed: _working ? null : () => _goTo(d, _step - 1),
              child: const Text('Voltar'),
            ),
          const Spacer(),
          if (last)
            FilledButton.icon(
              key: const ValueKey('create-project'),
              onPressed: _working || _s.busy ? null : () => _create(d),
              icon: const Icon(Icons.check),
              label: const Text('Criar projeto'),
            )
          else
            FilledButton(
              key: const ValueKey('next-step'),
              onPressed: _working || _s.busy ? null : () => _goTo(d, _step + 1),
              child: const Text('Próximo'),
            ),
        ],
      ),
    ];
  }

  /// A base local ficou para trás: alvos e recursos novos só aparecem depois
  /// de atualizar.
  Widget _outdatedBase() => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 12),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'A base local tem atualização. Alvos e recursos novos só aparecem '
              'depois de atualizar. Os projetos já criados não mudam.',
            ),
            OperationPanel(
              running: _s.busy,
              lines: _s.log,
              status: _s.message,
              onCancel: _s.cancel,
            ),
            if (!_s.busy)
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton(
                  key: const ValueKey('update-base'),
                  onPressed: _working ? null : _s.updateBase,
                  child: const Text('Atualizar a base'),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
