/// Editor de um projeto sobre o `platform show|apply|check`: o app guarda as
/// alterações que o usuário fez e o Tools confere, deriva e grava.
library;

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../diagram.dart';
import '../libraries.dart';
import '../memory_types.dart';
import '../project.dart';
import '../quartus.dart';
import '../forced_choices.dart';
import '../required_extensions.dart';
import '../widgets/core_settings_form.dart';
import '../software.dart';
import '../tools/api.dart';
import '../tools/changes.dart';
import '../tools/envelope.dart';
import '../tools/models.dart';
import '../tools/runner.dart';
import '../widgets/asic_report.dart';
import '../widgets/libraries_progress.dart';
import '../widgets/core_picker.dart';
import '../widgets/forced_dialog.dart';
import '../widgets/document_editor.dart';
import '../widgets/memory_form.dart';
import '../widgets/migration.dart';
import '../widgets/overview.dart';
import '../widgets/panels.dart';
import '../widgets/peripherals_form.dart';
import '../widgets/project_settings.dart';
import 'migrate_page.dart';

/// Chaves de primeiro nível que têm aba própria.
/// Os nomes com que o mapa resolvido mostra as duas regiões do Tools.
const _regionTitles = {'INSTR': 'INSTRUCTIONS'};

const _memoryKeys = [
  'memory',
  'boot',
  'instr_banks',
  'reserved',
  'address_bits',
];
const _ownTabs = {'core', 'peripherals', ..._memoryKeys};

const _programTimeout = Duration(minutes: 30);

class EditorPage extends StatefulWidget {
  const EditorPage({
    super.key,
    required this.project,
    required this.api,
    this.software,
    this.quartus,
  });

  final Project project;
  final ToolsApi api;

  /// O Quartus que compila a FPGA; null procura o do computador.
  final Quartus? quartus;

  /// As operações do SDK; null usa o [ToolsApi.runner].
  final SoftwareSdk? software;

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  PlatformView? _view;
  PendingDocument? _pending;
  BaseDescription? _description;
  List<Problem> _problems = const [];
  final List<String> _log = [];
  String _status = '';
  CancelToken? _cancel;
  int _generation = 0;

  /// As bibliotecas C e C++ estão sendo geradas.
  bool _generatingLibraries = false;

  /// Alterações feitas pelos formulários e pelos campos genéricos: cada lado
  /// faz os campos do outro nascerem de novo.
  int _formEdits = 0;
  int _rawEdits = 0;

  /// O que o `asic generate` e o `asic check` responderam; valem para o
  /// arquivo como está, e somem quando ele muda.
  AsicFiles? _asicFiles;
  Answer<AsicReport>? _asicReport;

  /// O programa escolhido para a placa.
  String? _boardProgram;

  /// O resultado do último Conferir, para a Visão geral.
  CheckSummary? _lastCheck;

  late final Quartus? _quartus =
      widget.quartus ?? Quartus.find(Platform.environment);

  Project get _project => widget.project;
  ToolsApi get _api => widget.api;
  SoftwareSdk get _sdk => widget.software ?? SoftwareSdk(_api.runner);
  bool get _busy => _cancel != null;
  bool get _dirty => _pending?.dirty ?? false;

  /// Os projetos antigos não têm os alvos da `Platform`, de onde o Tools
  /// deriva: as alterações vão sem derivação.
  bool get _derive => !_project.legacy;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    await _run('Lendo a plataforma', (operation) async {
      await _read(operation);
    });
    if (!mounted || _view == null || _description != null) return;
    await _run('Consultando a placa', (operation) async {
      final answer = await _api.describe(
        project: _project,
        board: _view!.board,
        operation: operation,
      );
      _description = answer.value;
    }, keepProblems: true);
  }

  /// Relê o arquivo e descarta as alterações pendentes.
  Future<void> _read(Operation operation) async {
    final answer = await _api.show(_project, operation: operation);
    _view = answer.value;
    _pending = PendingDocument(answer.value.document);
    _generation++;
    _forgetAsic();
  }

  void _forgetAsic() {
    _asicFiles = null;
    _asicReport = null;
  }

  /// Uma operação por vez, com a saída ao vivo, o cancelamento e as falhas.
  Future<bool> _run(
    String label,
    Future<void> Function(Operation) action, {
    bool keepProblems = false,
  }) async {
    if (_busy || !mounted) return false;
    final cancel = CancelToken();
    setState(() {
      _cancel = cancel;
      _status = '$label…';
      _log.clear();
      if (!keepProblems) _problems = const [];
    });
    ToolsError? failure;
    String? other;
    try {
      await action(Operation(cancel: cancel, onLog: _line));
    } on ToolsError catch (e) {
      failure = e;
    } on Exception catch (e) {
      other = '$e';
    }
    if (!mounted) return false;
    setState(() {
      _cancel = null;
      if (failure != null) {
        _status = '$label: ${failure.message}';
        _problems = failure.problems;
      } else if (other != null) {
        _status = '$label: $other';
      } else if (_status == '$label…') {
        _status = '';
      }
    });
    if (failure?.code == 'stale_revision') await _offerReload();
    // A geração falha depois de gravar, e um cancelamento pode pegar a
    // gravação no meio: o que vale é o que está no disco.
    if (const {
      'generation_failed',
      'cancelled',
      'timeout',
    }.contains(failure?.code)) {
      await _reloadQuietly();
    }
    return failure == null && other == null;
  }

  void _line(String line) {
    if (mounted) setState(() => _log.add(line));
  }

  Future<void> _reloadQuietly() async {
    try {
      final answer = await _api.show(_project);
      if (!mounted || answer.value.revision == _view?.revision) return;
      setState(() {
        _view = answer.value;
        _pending = PendingDocument(answer.value.document);
        _generation++;
        _forgetAsic();
      });
    } on ToolsError catch (e) {
      if (mounted) setState(() => _status = '$_status\n${e.message}');
    }
  }

  Future<void> _offerReload() async {
    final reload = await confirm(
      context,
      title: 'O arquivo mudou',
      text:
          'O platform.yaml foi alterado por fora desde que o app o leu. '
          'Reler descarta as alterações pendentes.',
      accept: 'Reler',
    );
    if (reload) await _run('Lendo a plataforma', _read);
  }

  /// Confere sem gravar: com alterações, o que o `apply` faria.
  Future<void> _check() async {
    CheckSummary? result;
    final ok = await _run('Conferindo', (operation) async {
      if (_dirty) {
        final answer = await _api.apply(
          _project,
          _pending!.changes,
          revision: _view!.revision,
          derive: _derive,
          dryRun: true,
          operation: operation,
        );
        _problems = answer.problems;
        result = CheckSummary.of(answer.problems, passed: true);
        _status =
            'As alterações passam.${_derived(answer.value)} Nada foi gravado.';
      } else {
        final answer = await _api.check(_project, operation: operation);
        _problems = answer.problems;
        result = CheckSummary.of(answer.problems, passed: answer.value);
        _status = answer.value
            ? 'A plataforma passa na conferência.'
            : 'A plataforma tem erros.';
      }
    });
    if (!mounted) return;
    // Uma conferência que o Tools recusou com achados também é um resultado.
    if (!ok && result == null && _problems.isNotEmpty) {
      result = CheckSummary.of(_problems, passed: false);
    }
    if (result != null) setState(() => _lastCheck = result);
  }

  String _derived(ApplyResult result) => result.derived.isEmpty
      ? ''
      : ' O Tools também atualiza: ${result.derived.map((p) => p.join('.')).join(', ')}.';

  /// Grava as alterações e, com [generate], gera o hardware.
  Future<void> _apply({required bool generate}) async {
    var waiting = false;
    final ok = await _run(generate ? 'Gerando' : 'Salvando', (operation) async {
      final answer = await _api.apply(
        _project,
        _pending!.changes,
        revision: _view!.revision,
        derive: _derive,
        generate: generate,
        operation: operation,
      );
      await _read(operation);
      _problems = answer.problems;
      // O Tools grava, mas não gera, com pendências de uma migração.
      waiting = generate && answer.value.pending.any((i) => i.blocking);
      final done = waiting
          ? 'Salvo. O hardware só é gerado depois de resolver as pendências '
                'da migração.'
          : generate
          ? 'Hardware gerado.'
          : 'Salvo.';
      _status = '$done${_derived(answer.value)}';
    });
    if (ok && generate && !waiting && hasSoftware(_project)) {
      await _refreshDrivers();
    }
    // O núcleo gravado decide as bibliotecas, mesmo sem gerar o hardware.
    if (ok) await _libraries();
  }

  /// Confere as bibliotecas C e C++ do núcleo e gera as que faltam. Sem nada
  /// a dizer, o estado da operação anterior continua na tela.
  Future<void> _libraries() async {
    if (_project.legacy || !hasSoftware(_project)) return;
    final before = _status;
    await _run('Conferindo as bibliotecas C e C++', (operation) async {
      final outcome = await ProjectLibraries(_api.runner).ensure(
        _project,
        operation: operation,
        onGenerating: () {
          if (!mounted) return;
          setState(() {
            _generatingLibraries = true;
            _status = 'Gerando as bibliotecas C e C++ deste núcleo…';
          });
        },
      );
      _status = [before, outcome.message].where((t) => t.isNotEmpty).join('\n');
    }, keepProblems: true);
    if (mounted) setState(() => _generatingLibraries = false);
  }

  /// Resolve pendências da migração, com as operações que o Tools deu.
  Future<void> _resolve(
    List<MigrationItem> items, [
    List<Change> changes = const [],
  ]) => _run('Resolvendo', (operation) async {
    if (_dirty) {
      _status = 'Salve ou descarte as alterações antes.';
      return;
    }
    final answer = await _api.apply(
      _project,
      changes,
      revision: _view!.revision,
      derive: _derive,
      resolve: [for (final item in items) item.id],
      operation: operation,
    );
    await _read(operation);
    _problems = answer.problems;
    final left = _view!.pending.where((i) => i.blocking).length;
    _status = left == 0
        ? 'Resolvido. Nada mais impede gerar o hardware.'
        : 'Resolvido. Faltam $left pendências que impedem gerar.';
  });

  /// Leva à aba onde a pendência se resolve; um bloco a ligar em pinos
  /// livres volta ao documento para a pessoa escolher os pinos.
  void _goTo(BuildContext tabs, MigrationItem item, [MigrationOption? option]) {
    final block = option?.value ?? const {};
    if (block.isNotEmpty && item.path.length == 2) {
      _pending!.set(item.path, block);
      _formChanged();
    }
    final tab = migrationTab(item);
    if (tab != null) DefaultTabController.of(tabs).animateTo(tab.position);
  }

  /// Escolhe a placa e a pasta, e abre o projeto criado no lugar deste.
  Future<void> _migrate() async {
    final created = await Navigator.of(context).push<Project>(
      MaterialPageRoute(
        builder: (_) => MigratePage(project: _project, api: _api),
      ),
    );
    if (created == null || !mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => EditorPage(
          project: created,
          api: _api,
          software: widget.software,
          quartus: widget.quartus,
        ),
      ),
    );
  }

  /// Só os projetos de placa, num Tools que sabe migrar.
  bool get _canMigrate =>
      (_description?.canMigrate ?? false) &&
      !_project.legacy &&
      _view?.target == 'fpga' &&
      _view?.board != null;

  Future<void> _discard() async {
    final discard = await confirm(
      context,
      title: 'Descartar alterações?',
      text: 'As alterações que não foram salvas serão perdidas.',
      accept: 'Descartar',
    );
    if (!discard || !mounted) return;
    setState(() {
      _pending = PendingDocument(_view!.document);
      _problems = const [];
      _status = '';
      _generation++;
    });
  }

  Future<void> _reload() async {
    if (_dirty) {
      final reload = await confirm(
        context,
        title: 'Descartar alterações?',
        text: 'Reler o arquivo perde as alterações que não foram salvas.',
        accept: 'Descartar',
      );
      if (!reload) return;
    }
    await _run('Lendo a plataforma', _read);
  }

  Future<void> _leave() async {
    final leave = await confirm(
      context,
      title: _busy ? 'Cancelar a operação?' : 'Descartar alterações?',
      text: _busy
          ? 'Há uma operação em andamento. Sair a cancela.'
          : 'O platform.yaml tem alterações que não foram salvas.',
      accept: _busy ? 'Cancelar e sair' : 'Descartar',
      refuse: _busy ? 'Esperar' : 'Continuar editando',
    );
    if (!leave || !mounted) return;
    _cancel?.cancel();
    setState(() {
      _cancel = null;
      _pending = _view == null ? null : PendingDocument(_view!.document);
    });
    // O PopScope só libera a saída no quadro seguinte.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  void _rawChanged() => setState(() {
    _rawEdits++;
    _lastCheck = _lastCheck?.asStale;
  });
  void _formChanged() {
    // O que a memória pede do núcleo (Zifencei, AccessFaults) é ligado sozinho.
    final pending = _pending;
    final forced = pending == null
        ? const <Forced>[]
        : syncRequiredExtensions(pending);
    setState(() {
      _formEdits++;
      _lastCheck = _lastCheck?.asStale;
    });
    _announce(forced);
  }

  /// Avisa, num pop-up, o que uma escolha ligou ou desligou em outra parte.
  void _announce(List<Forced> forced) {
    if (forced.isEmpty || !mounted) return;
    showForcedDialog(context, forced);
  }

  // ---- telas ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final view = _view;
    final asic = view?.target == 'asic';
    return PopScope(
      canPop: !_dirty && !_busy,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) await _leave();
      },
      child: DefaultTabController(
        length: asic ? 9 : 8,
        child: Scaffold(
          appBar: AppBar(
            title: Text('${_project.name}${_dirty ? ' •' : ''}'),
            actions: [
              _action(
                'check',
                Icons.rule,
                'Conferir',
                view == null ? null : _check,
              ),
              _action(
                'save',
                Icons.save,
                'Salvar',
                _dirty ? () => _apply(generate: false) : null,
              ),
              _action(
                'generate',
                Icons.build,
                'Gerar',
                view == null ? null : () => _apply(generate: true),
              ),
              _action(
                'discard',
                Icons.undo,
                'Descartar',
                _dirty ? _discard : null,
              ),
              _action('reload', Icons.refresh, 'Reler', _reload),
              if (_canMigrate)
                IconButton(
                  key: const ValueKey('action-migrate'),
                  tooltip: _dirty
                      ? 'Salve antes de migrar para outra placa'
                      : 'Migrar para outra placa',
                  onPressed: _busy || _dirty ? null : _migrate,
                  icon: const Icon(Icons.drive_file_move_outline),
                  color: Colors.white,
                  disabledColor: Colors.white38,
                ),
              const SizedBox(width: 8),
            ],
            bottom: view == null
                ? null
                : TabBar(
                    isScrollable: true,
                    tabs: [
                      const Tab(text: 'Visão geral'),
                      const Tab(text: 'Núcleo'),
                      const Tab(text: 'Memória'),
                      const Tab(text: 'Periféricos'),
                      const Tab(text: 'Outros'),
                      const Tab(text: 'Diagrama'),
                      const Tab(text: 'Programas'),
                      const Tab(text: 'Software'),
                      if (asic) const Tab(text: 'ASIC'),
                    ],
                  ),
          ),
          body: Column(
            children: [
              Expanded(
                child: view == null
                    ? Center(
                        child: _busy
                            ? const CircularProgressIndicator()
                            : Text(
                                'Não foi possível ler ${_project.platformFile}.',
                              ),
                      )
                    : TabBarView(
                        children: [
                          _overviewTab(view),
                          _coreTab(),
                          _memoryTab(view),
                          _peripheralsTab(view),
                          _othersTab(),
                          _diagramTab(view),
                          _programsTab(),
                          _softwareTab(),
                          if (asic) _asicTab(),
                        ],
                      ),
              ),
              _footer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _action(
    String key,
    IconData icon,
    String label,
    VoidCallback? onPressed,
  ) => TextButton.icon(
    key: ValueKey('action-$key'),
    style: TextButton.styleFrom(
      foregroundColor: Colors.white,
      disabledForegroundColor: Colors.white38,
    ),
    onPressed: _busy ? null : onPressed,
    icon: Icon(icon),
    label: Text(label),
  );

  Widget _footer() {
    if (!_busy && _status.isEmpty && _problems.isEmpty && _log.isEmpty) {
      return const SizedBox.shrink();
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 260),
      child: Material(
        elevation: 4,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OperationPanel(
                running: _busy,
                lines: _log,
                status: _status,
                onCancel: _cancel?.cancel,
                height: 80,
                progress: _generatingLibraries
                    ? const LibrariesProgress()
                    : null,
              ),
              ProblemList(problems: _problems),
            ],
          ),
        ),
      ),
    );
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _page(List<Widget> children) =>
      ListView(padding: const EdgeInsets.all(16), children: children);

  Widget _editor(List<Object> path) => DocumentEditor(
    pending: _pending!,
    path: path,
    generation: _generation + _formEdits,
    onChanged: _rawChanged,
  );

  /// Os campos genéricos, para o que os formulários não cobrem.
  Widget _allFields(
    String id,
    String title,
    List<Widget> children, {
    bool expanded = false,
  }) => ExpansionTile(
    // Sem `PageStorageKey`, aqui e nos blocos de dentro: o aberto/fechado
    // seria lido pelos campos de texto como a posição de rolagem.
    key: ValueKey('all:$id'),
    tilePadding: EdgeInsets.zero,
    title: Text(title),
    initiallyExpanded: expanded,
    childrenPadding: const EdgeInsets.only(bottom: 8),
    children: children,
  );

  Widget _overviewTab(PlatformView view) {
    final board = _description?.board(view.board);
    return _page([
      if (view.pending.isNotEmpty)
        // O contexto abaixo das abas, para o atalho trocar de aba.
        Builder(
          builder: (tabs) => PendingList(
            from: view.migratedFrom,
            items: view.pending,
            enabled: !_busy,
            onResolve: _resolve,
            onGo: (item, [option]) => _goTo(tabs, item, option),
          ),
        ),
      if (_project.legacy)
        const Card(
          child: Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Projeto no formato antigo (com o Insper-RISC-V). Dá para conferir, '
              'editar e gerar, mas o Tools não deriva nada: endereços, interrupções e '
              'o que mais decorrer de uma alteração você ajusta à mão.',
            ),
          ),
        ),
      Builder(
        builder: (tabs) => OverviewBody(
          view: view,
          projectName: _project.name,
          board: board,
          profiles: _description?.profiles,
          dirty: _dirty,
          check: _lastCheck,
          busy: _busy,
          boardLoading:
              board == null && _description == null && view.board != null,
          onCheck: _check,
          onOpenTab: (tab) =>
              DefaultTabController.of(tabs).animateTo(tab.position),
        ),
      ),
    ]);
  }

  Widget _regions(PlatformView view) {
    Widget line(String text) =>
        SelectableText(text, style: const TextStyle(fontFamily: 'monospace'));
    // A FLASH e a RAM resolvidas são a faixa do conjunto; cada memória vem
    // abaixo da sua.
    List<Widget> parts(String side) {
      final memories = memoriesOf(view.document, side);
      final bases = memoryBases(view.document, side);
      return [
        if (memories.length > 1)
          for (final (i, memory) in memories.indexed)
            line(
              '${'  memória ${i + 1}'.padRight(14)} '
              '${bases[i] == null ? '?' : addressText(bases[i]!)}'
              '  ${memory['size']}  ${memory['type']}'
              '${memory['storage'] == 'lut' ? ' (LUTs)' : ''}',
            ),
      ];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final r in view.regions) ...[
          line(
            '${(_regionTitles[r.name] ?? r.name).padRight(14)} ${r.base}  ${shortBytes(r.sizeBytes)}'
            '${r.kind == null ? '' : '  ${r.kind}'}',
          ),
          if (r.name == 'INSTR') ...parts('instructions'),
          if (r.name == 'DATA') ...parts('data'),
        ],
      ],
    );
  }

  List<String> get _extensions {
    final core = _pending!.current['core'];
    final list = core is Map ? core['extensions'] : null;
    return [
      if (list is List)
        for (final e in list) '$e',
    ];
  }

  /// A escolha da base e das extensões, a mesma da criação. O que o arquivo
  /// lista e a matriz não conhece fica à parte, e continua na lista.
  List<Widget> _corePicker(ProfilesInfo profiles, Map<dynamic, dynamic> core) {
    final names = {
      for (final e in [
        for (final e in profiles.extensions) e.name,
        ...profiles.extras,
      ])
        e.toLowerCase(): e,
    };
    final listed = _extensions;
    final selected = {for (final e in listed) ?names[e.toLowerCase()]};
    final unknown = [
      for (final e in listed)
        if (!names.containsKey(e.toLowerCase())) e,
    ];
    final base =
        'rv${core['xlen'] ?? 32}${'${core['base'] ?? 'I'}'.toLowerCase()}';
    return [
      CorePicker(
        profiles: profiles,
        base: base,
        selected: selected,
        required: requiredExtensions(_pending!.current),
        onForced: _announce,
        onChanged: (to, chosen) {
          if (to != base) {
            _pending!
              ..set(['core', 'xlen'], int.parse(to.substring(2, 4)))
              ..set(['core', 'base'], to.substring(4).toUpperCase());
          }
          if (chosen.length != selected.length ||
              !chosen.containsAll(selected)) {
            _pending!.set(
              ['core', 'extensions'],
              [...coreExtensions(profiles, chosen), ...unknown],
            );
          }
          _formChanged();
        },
      ),
      if (unknown.isNotEmpty) ...[
        _title('Fora da matriz do Tools'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final name in unknown)
              InputChip(
                key: ValueKey('unknown-$name'),
                label: Text(name),
                onDeleted: () {
                  _pending!.set(
                    ['core', 'extensions'],
                    [
                      for (final e in listed)
                        if (e != name) e,
                    ],
                  );
                  _formChanged();
                },
              ),
          ],
        ),
      ],
      CoreSettingsForm(
        key: ValueKey('core-settings:$_generation'),
        profiles: profiles,
        pending: _pending!,
        onChanged: _formChanged,
        onForced: _announce,
      ),
      const SizedBox(height: 12),
      const Text('A combinação é conferida pelo Tools em Conferir.'),
    ];
  }

  Widget _coreTab() {
    final core = _pending!.current['core'];
    final profiles = _description?.profiles;
    if (core is! Map) {
      return _page([const Text('A plataforma não tem a seção core.')]);
    }
    return _page([
      if (profiles == null)
        const Text(
          'A lista de extensões do Tools ainda não carregou; os campos abaixo continuam valendo.',
        )
      else
        ..._corePicker(profiles, core),
      const SizedBox(height: 16),
      _allFields('core', 'Todos os campos de core', [
        _editor(['core']),
      ], expanded: profiles == null),
    ]);
  }

  Widget _section(String key) => ExpansionTile(
    key: ValueKey('section:$key@$_generation'),
    title: Text(key),
    initiallyExpanded: true,
    childrenPadding: const EdgeInsets.only(left: 16),
    children: [
      _editor([key]),
    ],
  );

  Widget _memoryTab(PlatformView view) {
    // O projeto antigo fica só com os campos: sem derivação, o formulário
    // deixaria o resto desatualizado.
    final form = !_project.legacy;
    final sections = [
      for (final key in _memoryKeys)
        if (_pending!.current.containsKey(key))
          if (_pending!.current[key] case Map() || List())
            _section(key)
          else
            _editor([key]),
    ];
    return _page([
      _title('Mapa resolvido (do arquivo salvo)'),
      _regions(view),
      const SizedBox(height: 8),
      if (form) ...[
        MemoryForm(
          pending: _pending!,
          onChanged: _formChanged,
          hasBoard: view.target == 'fpga' && view.board != null,
          board: switch (_description?.board(view.board)) {
            final board? => boardWithChipSizes(board, _project.chipsFolder),
            null => null,
          },
          revision: _generation + _rawEdits,
          hasDecoder: _project.hasRangeDecoder,
          lutStorage: _description?.lutStorage ?? false,
          onchipLutStorage: _description?.onchipLutStorage ?? false,
          bootLutStorage: _description?.bootLutStorage ?? false,
          onchipWithBus: _description?.onchipFirstWithBus ?? false,
          freeDataBase: _description?.dataFreeBase ?? false,
          bankStep: _description?.bankStepBytes,
          resolved: view,
        ),
        const SizedBox(height: 16),
        _allFields('memory', 'Todos os campos de memória', sections),
      ] else
        ...sections,
    ]);
  }

  /// O `console` aparece com os periféricos nas placas que têm os pinos.
  bool get _consoleChoice =>
      _description?.board(_view?.board)?.uartPins ?? false;

  Widget _othersTab() {
    final keys = [
      for (final k in _pending!.current.keys)
        if (!_ownTabs.contains(k)) k,
    ];
    // O que os cartões não conhecem não pode ficar escondido.
    final unknown = [
      for (final k in keys)
        if (!settingsKeys.contains(k)) k,
    ];
    return _page([
      ProjectSettings(
        pending: _pending!,
        revision: _generation + _rawEdits,
        onChanged: _formChanged,
        consoleElsewhere: _consoleChoice,
      ),
      _allFields(
        'others',
        unknown.isEmpty
            ? 'Avançado: todos os campos'
            : 'Avançado: todos os campos (há ${unknown.join(', ')})',
        [
          for (final key in keys)
            if (_pending!.current[key] case Map() || List())
              _section(key)
            else
              _editor([key]),
        ],
        expanded: unknown.isNotEmpty,
      ),
    ]);
  }

  Widget _peripheralsTab(PlatformView view) {
    final description = _description;
    final board = description?.board(view.board);
    final console = '${_pending!.current['console'] ?? 'jtag'}';
    return _page([
      if (description == null)
        const Text(
          'As ofertas da placa e os tipos de periférico ainda não carregaram.',
        ),
      PeripheralsForm(
        pending: _pending!,
        onChanged: _formChanged,
        offers: view.board == null
            ? description?.target(view.target)?.peripherals ?? const []
            : board?.peripherals ?? const [],
        kinds: description?.kinds ?? const [],
        board: board,
        pins: board?.pins ?? const [],
        pinChoice: description?.peripheralPins ?? false,
        resolved: {for (final r in view.peripherals) r.name: r},
        revision: _generation + _rawEdits,
        details: (key) => _allFields('peripheral:$key', 'Todos os campos', [
          _editor(['peripherals', key]),
        ]),
        onRenameRefused: (key, to) => setState(
          () => _status =
              'Não dá para renomear $key para "$to": já existe ou está vazio.',
        ),
      ),
      if (_consoleChoice) ...[
        _title('Console'),
        DropdownButtonFormField<String>(
          key: ValueKey('console@${_generation + _rawEdits}'),
          initialValue: console,
          items: [
            const DropdownMenuItem(
              value: 'jtag',
              child: Text('JTAG (sem pinos)'),
            ),
            const DropdownMenuItem(
              value: 'pinos',
              child: Text('UART nos pinos da placa'),
            ),
            if (!const {'jtag', 'pinos'}.contains(console))
              DropdownMenuItem(value: console, child: Text(console)),
          ],
          onChanged: (v) {
            _pending!.set(['console'], v);
            _formChanged();
          },
        ),
      ],
    ]);
  }

  Widget _diagramTab(PlatformView view) {
    final core = _pending!.current['core'];
    final cpu = buildCpuDiagram(
      _extensions,
      baseE: core is Map && '${core['base']}'.toUpperCase() == 'E',
      implies: _description?.profiles.implies ?? const {},
    );
    return _page([
      _title('Sistema (do arquivo salvo)'),
      DiagramView(
        diagram: buildTopDiagram(
          view.document,
          view.peripherals,
          memories: view.memories,
        ),
        height: 420,
      ),
      const SizedBox(height: 16),
      _title('Núcleo'),
      DiagramView(diagram: cpu),
      const SizedBox(height: 12),
      DiagramLegend(active: cpu.active),
    ]);
  }

  /// Um comando do Tools que usa o `config.yaml` da plataforma.
  /// Roda um comando do Tools, ou vários em ordem: o primeiro que falha
  /// encerra.
  Future<void> _program(
    String label,
    List<String> args, {
    List<String>? before,
  }) => _run(label, (operation) async {
    for (final step in [?before, args]) {
      final result = await _api.runner.run(
        [
          '--root',
          _project.workspace,
          '--config',
          p.relative(_project.configFile, from: _project.workspace),
          ...step,
        ],
        cwd: _project.workspace,
        mounts: [_project.folder],
        timeout: _programTimeout,
        cancel: operation.cancel,
        onLog: operation.onLog,
      );
      for (final line in result.out.trim().split('\n')) {
        if (line.isNotEmpty) operation.onLog?.call(line);
      }
      _status = switch (result.outcome) {
        RunOutcome.cancelled => '$label: cancelado.',
        RunOutcome.timedOut => '$label: passou do tempo limite.',
        RunOutcome.done =>
          result.ok
              ? '$label: terminou.'
              : '$label: falhou (código ${result.code}).',
      };
      if (result.outcome != RunOutcome.done || !result.ok) return;
    }
  });

  Future<void> _buildFpga(Quartus quartus) => _run('Compilando a FPGA', (
    operation,
  ) async {
    final result = await buildFpga(
      _api.runner,
      quartus,
      _project,
      cancel: operation.cancel,
      onLog: operation.onLog,
    );
    _status = switch (result.outcome) {
      RunOutcome.cancelled => 'Compilação da FPGA: cancelada.',
      RunOutcome.timedOut => 'Compilação da FPGA: passou do tempo limite.',
      RunOutcome.done =>
        result.ok
            ? ['FPGA compilada.', ?FpgaSummary.read(_project)?.text].join('\n')
            : 'Compilação da FPGA: falhou (código ${result.code}).',
    };
  });

  /// Gravar apaga o que roda na placa: sempre pergunta antes.
  Future<void> _flash(Quartus quartus, String name, String mif) async {
    final accepted = await confirm(
      context,
      title: 'Gravar a placa?',
      text:
          'A FPGA é compilada de novo com o programa "$name" e a placa ligada '
          'a este computador é reprogramada. O que está rodando nela é perdido.',
      accept: 'Gravar',
      refuse: 'Cancelar',
    );
    if (!accepted || !mounted) return;
    await _board(
      'Gravando a placa',
      'Placa gravada.',
      (operation) => flashBoard(
        _api.runner,
        quartus,
        _project,
        mif,
        cancel: operation.cancel,
        onLog: operation.onLog,
      ),
    );
  }

  Future<void> _board(
    String label,
    String done,
    Future<RunResult> Function(Operation) action,
  ) => _run(label, (operation) async {
    final result = await action(operation);
    _status = switch (result.outcome) {
      RunOutcome.cancelled => '$label: cancelado.',
      RunOutcome.timedOut => '$label: passou do tempo limite.',
      RunOutcome.done when result.ok => done,
      // Um Tools antigo na imagem ainda pede o repositório Tests.
      RunOutcome.done when result.err.contains('prepare Tests first') =>
        '$label: a imagem dev_tools é antiga. Atualize-a nas configurações.',
      RunOutcome.done => '$label: falhou (código ${result.code}).',
    };
  });

  /// Só os projetos de placa no formato atual têm o `project build`.
  List<Widget> _boardSection() {
    if (_project.legacy || _project.board.isEmpty || _view?.target != 'fpga') {
      return const [];
    }
    final quartus = _quartus;
    final programs = boardPrograms(_project);
    final name = programs.containsKey(_boardProgram) ? _boardProgram : null;
    final ready = quartus != null && !_busy && !_dirty && name != null;
    return [
      const SizedBox(height: 24),
      _title('Placa'),
      Text(
        quartus == null
            ? 'Quartus não encontrado. Instale-o em $quartusDefaultRoot ou '
                  'aponte QUARTUS_ROOT e QUARTUS_VERSION antes de abrir o app.'
            : 'Compila o hardware com o Quartus ${quartus.version}. Leva '
                  'alguns minutos e não grava a placa. Salve ou gere as '
                  'alterações antes.',
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton(
          onPressed: quartus == null || _busy || _dirty
              ? null
              : () => _buildFpga(quartus),
          child: const Text('Compilar a FPGA'),
        ),
      ),
      const SizedBox(height: 16),
      Text(
        programs.isEmpty
            ? 'Para gravar a placa, compile antes um programa (botão Compilar).'
            : 'Escolha o programa. Gravar a placa compila a FPGA com ele; '
                  'Conferir na placa o carrega na placa já gravada.',
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          DropdownButton<String>(
            key: const ValueKey('board-program'),
            value: name,
            hint: const Text('Programa'),
            items: [
              for (final program in programs.keys)
                DropdownMenuItem(value: program, child: Text(program)),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() => _boardProgram = value),
          ),
          FilledButton.tonal(
            onPressed: ready
                ? () => _flash(quartus, name, programs[name]!)
                : null,
            child: const Text('Gravar a placa'),
          ),
          FilledButton.tonal(
            onPressed: ready
                ? () => _board(
                    'Conferindo na placa',
                    'O programa "$name" passou na placa.',
                    (operation) => runOnBoard(
                      _api.runner,
                      quartus,
                      _project,
                      name,
                      cancel: operation.cancel,
                      onLog: operation.onLog,
                    ),
                  )
                : null,
            child: const Text('Conferir na placa'),
          ),
        ],
      ),
    ];
  }

  Future<void> _generateAsic() =>
      _run('Gerando o projeto ASIC', (operation) async {
        _forgetAsic();
        final answer = await _api.asicGenerate(_project, operation: operation);
        _asicFiles = answer.value;
        _problems = answer.problems;
        _status = 'Projeto ASIC gerado.';
      });

  Future<void> _checkAsic() => _run('Conferindo a netlist', (operation) async {
    _asicReport = null;
    final answer = await _api.asicCheck(_project, operation: operation);
    _asicReport = answer;
    _status = answer.value.passed
        ? 'A netlist passou na conferência estrutural.'
        : 'A netlist foi reprovada. Os erros estão na aba ASIC.';
  });

  Widget _asicTab() {
    final blocked = _busy || _dirty;
    return _page([
      const Text(
        'Gerar escreve o topo e os arquivos de entrega. Conferir sintetiza o '
        'projeto e examina a netlist, o que leva alguns minutos. Os dois leem o '
        'arquivo salvo.',
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [
          FilledButton(
            key: const ValueKey('asic-generate'),
            onPressed: blocked ? null : _generateAsic,
            child: const Text('Gerar projeto ASIC'),
          ),
          FilledButton.tonal(
            key: const ValueKey('asic-check'),
            onPressed: blocked ? null : _checkAsic,
            child: const Text('Conferir netlist'),
          ),
        ],
      ),
      if (_dirty) const Text('Salve as alterações antes.'),
      if (_asicReport case final answer?)
        AsicReportView(report: answer.value, problems: answer.problems),
      if (_asicFiles case final files?) AsicFilesView(files: files),
    ]);
  }

  Widget _programsTab() {
    final config = File(_project.configFile).existsSync();
    VoidCallback? run(
      String label,
      List<String> args, {
      List<String>? before,
    }) => !config || _busy ? null : () => _program(label, args, before: before);
    return _page([
      const Text(
        'Compila os programas do projeto (tests/c e tests/asm) na imagem dev_tools. '
        'A simulação vale nos alvos de simulação e ASIC. Grave o hardware '
        'antes (Gerar).',
      ),
      const SizedBox(height: 12),
      if (!config)
        Text(
          'Este projeto não tem config.yaml: foi criado sem a compilação de programas.',
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [
          FilledButton(
            onPressed: run('Compilar', ['compile', '--emit', 'mif']),
            child: const Text('Compilar'),
          ),
          FilledButton.tonal(
            // O Spike lê o que o compilar grava: sem isso ele falha.
            onPressed: run(
              'Spike',
              ['spike-run'],
              before: ['compile', '--emit', 'mif'],
            ),
            child: const Text('Rodar no Spike'),
          ),
          FilledButton.tonal(
            onPressed: const {'simulation', 'asic'}.contains(_view?.target)
                ? run(
                    'Simular',
                    ['sim'],
                    // Cada alvo lê o que um `--emit` grava: o de simulação o
                    // `hex`, o ASIC o `mif`.
                    before: [
                      'compile',
                      '--emit',
                      _view?.target == 'simulation' ? 'hex' : 'mif',
                    ],
                  )
                : null,
            child: const Text('Simular (GHDL/cocotb)'),
          ),
        ],
      ),
      ..._boardSection(),
    ]);
  }

  Future<void> _createApplication(SoftwareLanguage language) async {
    var created = false;
    await _run('Criando o projeto ${language.label}', (operation) async {
      final result = await _sdk.create(
        _project,
        language,
        operation: operation,
      );
      created = result.ok;
      _status = result.ok
          ? 'Projeto ${language.label} criado com os drivers desta plataforma.'
          : 'Não foi possível criar o software:\n${result.out}${result.err}';
    });
    if (created) await _libraries();
  }

  Future<void> _refreshDrivers() =>
      _run('Atualizando os drivers', (operation) async {
        final result = await _sdk.refresh(_project, operation: operation);
        _status = result.ok
            ? 'Drivers da aplicação atualizados.'
            : 'Os drivers não foram atualizados:\n${result.out}${result.err}';
      }, keepProblems: true);

  Future<void> _openVSCode(String folder) async {
    String message;
    try {
      final result = await Process.run('code', [folder]);
      message = result.exitCode == 0
          ? 'Projeto aberto no VS Code.'
          : 'Abra a pasta no VS Code: $folder\n${result.stderr}';
    } on ProcessException {
      message = 'Abra esta pasta no VS Code: $folder';
    }
    if (mounted) setState(() => _status = message);
  }

  Widget _application(String name, String folder, VoidCallback? create) {
    final exists = hasApplication(folder);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: Icon(exists ? Icons.check_circle_outline : Icons.code),
        title: Text(name),
        subtitle: Text(exists ? folder : 'Ainda não criada.'),
        trailing: exists
            ? FilledButton(
                key: ValueKey('open-$name'),
                onPressed: _busy ? null : () => _openVSCode(folder),
                child: const Text('Abrir no VS Code'),
              )
            : OutlinedButton(
                key: ValueKey('create-$name'),
                onPressed: create,
                child: Text('Criar em $name'),
              ),
      ),
    );
  }

  Widget _softwareTab() {
    final reason = sdkUnavailable(_project);
    final existing = hasSoftware(_project);
    if (reason != null && !existing) {
      return _page([_title('Aplicações C, C++ e Rust'), Text(reason)]);
    }
    return _page([
      _title('Aplicações C, C++ e Rust'),
      const Text(
        'O código, os drivers e as configurações do VS Code usam o mapa e o núcleo '
        'deste projeto. O Dev Container usa o SDK incluído na própria pasta.',
      ),
      const SizedBox(height: 16),
      if (hasApplication(_project.folder))
        _application('Raiz do projeto', _project.folder, null),
      if (reason == null)
        for (final language in SoftwareLanguage.values)
          _application(
            language.label,
            softwareFolder(_project, language),
            _busy || _dirty ? null : () => _createApplication(language),
          ),
      if (_dirty) const Text('Salve as alterações antes.'),
      if (existing)
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: _busy ? null : _refreshDrivers,
            child: const Text('Atualizar drivers'),
          ),
        ),
    ]);
  }
}
