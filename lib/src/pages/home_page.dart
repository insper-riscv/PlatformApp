import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../project.dart';
import '../project_create.dart';
import '../tools/api.dart';
import '../tools/envelope.dart';
import '../tools/models.dart';
import '../tools/runner.dart';
import '../widgets/core_picker.dart';
import '../widgets/panels.dart';
import 'editor_page.dart';
import 'settings_page.dart';

enum _Mode { create, open }

/// As páginas da criação de um projeto, na ordem.
const _stepTitles = ['Início', 'Núcleo', 'Memória', 'Periféricos'];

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
  final _rom = TextEditingController();
  final _ram = TextEditingController();
  final _icache = TextEditingController();
  final _dcache = TextEditingController();

  _Mode _mode = _Mode.create;
  int _step = 0;
  String _target = 'fpga';
  String? _board;
  String? _console;
  final Set<String> _peripherals = {};
  bool _customCore = false;
  String? _coreBase;
  Set<String> _extensions = {};
  bool _software = true;
  bool _generate = true;

  CancelToken? _cancel;
  final List<String> _log = [];
  String _status = '';
  List<Problem> _problems = const [];

  AppState get _s => widget.state;
  bool get _working => _cancel != null;

  @override
  void dispose() {
    for (final c in [
      _projects,
      _openPath,
      _name,
      _rom,
      _ram,
      _icache,
      _dcache,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick(TextEditingController c) async {
    final dir = await FilePicker.getDirectoryPath(
      dialogTitle: 'Escolher pasta',
    );
    if (dir == null) return;
    setState(() => c.text = dir);
    if (c == _projects) await _s.setProjects(dir);
  }

  void _clearChoices() {
    _peripherals.clear();
    _console = null;
    for (final c in [_rom, _ram, _icache, _dcache]) {
      c.clear();
    }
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

  /// Muda de página. Para sair da primeira, ela precisa estar completa.
  void _goTo(BaseDescription d, int step) {
    final problem = step > 0 ? _startProblem(d) : null;
    setState(() {
      _status = problem ?? '';
      _problems = const [];
      _log.clear();
      _step = problem == null ? step : 0;
    });
  }

  /// O `new-project --spec`: só o que o usuário escolheu; o resto é padrão.
  Map<String, dynamic>? _spec(BaseDescription d) {
    final problem = _startProblem(d);
    if (problem != null) {
      _fail(problem);
      return null;
    }
    final target = d.target(_target)!;
    String? profile;
    if (_customCore) {
      profile = matchProfile(
        d.profiles,
        _coreBase ?? d.profiles.bases.first,
        _extensions,
      );
      if (profile == null) {
        _fail(
          'A matriz do núcleo não tem um perfil com as extensões escolhidas.',
        );
        return null;
      }
    }
    final caches = <String, int>{};
    for (final entry in {
      'icache_bits': _icache,
      'dcache_bits': _dcache,
    }.entries) {
      final text = entry.value.text.trim();
      if (text.isEmpty) continue;
      final bits = int.tryParse(text);
      if (bits == null) {
        _fail('O tamanho da cache é um número de bits (0 desliga).');
        return null;
      }
      caches[entry.key] = bits;
    }
    return {
      'name': _name.text.trim(),
      'target': _target,
      if (target.needsBoard) 'board': _board,
      'software': _software,
      'console': ?_console,
      'profile': ?profile,
      if (_rom.text.trim().isNotEmpty) 'rom': _rom.text.trim(),
      if (_ram.text.trim().isNotEmpty) 'ram': _ram.text.trim(),
      ...caches,
      'peripherals': _peripherals.toList(),
      'generate': _generate,
    };
  }

  void _fail(String text) => setState(() {
    _status = text;
    _problems = const [];
  });

  Future<void> _create(BaseDescription d) async {
    final spec = _spec(d);
    if (spec == null) return;
    await _s.setProjects(_projects.text.trim());
    final cancel = CancelToken();
    setState(() {
      _cancel = cancel;
      _log.clear();
      _problems = const [];
      _status = 'Criando o projeto…';
    });
    CreatedProject? made;
    try {
      made = await createProject(
        _s.api,
        spec,
        _s.settings.projects,
        operation: Operation(
          cancel: cancel,
          onLog: (line) {
            if (mounted) setState(() => _log.add(line));
          },
        ),
      );
      _status = made.generationError == null
          ? 'Projeto criado em ${made.folder}.'
          : 'O projeto ficou em ${made.folder}, mas a geração falhou: ${made.generationError!.message}';
      _problems = made.problems;
    } on ToolsError catch (e) {
      _status = e.message;
      _problems = e.problems;
    } on Exception catch (e) {
      _status = '$e';
    }
    if (!mounted) return;
    setState(() => _cancel = null);
    if (made != null) _openFolder(made.folder);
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
              constraints: const BoxConstraints(maxWidth: 860),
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
    final offers =
        board?.peripherals ??
        (target?.needsBoard ?? true ? const <Offer>[] : target!.peripherals);

    Widget title(String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(text, style: theme.textTheme.titleMedium),
    );

    List<Widget> start() => [
      if (_s.baseOutdated || _s.busy) _outdatedBase(),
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
                  ? (_) => setState(() {
                      _target = t.name;
                      _clearChoices();
                    })
                  : null,
            ),
        ],
      ),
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
          onChanged: (v) => setState(() {
            _board = v;
            _clearChoices();
          }),
        ),
        if (board != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_boardSummary(board), style: theme.textTheme.bodySmall),
          ),
      ],
    ];

    List<Widget> core() => [
      title('Núcleo'),
      SwitchListTile(
        key: const ValueKey('custom-core'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Escolher as extensões'),
        subtitle: const Text('Desligado: o núcleo padrão da base.'),
        value: _customCore,
        onChanged: (v) => setState(() {
          _customCore = v;
          _coreBase ??= d.profiles.bases.firstOrNull;
        }),
      ),
      if (_customCore)
        CorePicker(
          profiles: d.profiles,
          base: _coreBase ?? '',
          selected: _extensions,
          onChanged: (base, selected) => setState(() {
            _coreBase = base;
            _extensions = selected;
          }),
        ),
    ];

    List<Widget> memory() => [
      title('Memória'),
      ..._memoryFields(d, board, target),
    ];

    List<Widget> peripherals() => [
      title('Periféricos'),
      if (offers.isEmpty)
        const Text('Escolha a placa para ver o que ela oferece.'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final offer in offers)
            FilterChip(
              key: ValueKey('offer-${offer.name}'),
              label: Text(offer.name),
              tooltip: offer.signals.isEmpty
                  ? offer.key
                  : '${offer.key}: ${offer.signals.join(', ')}',
              selected: _peripherals.contains(offer.name),
              onSelected: (on) => setState(
                () => on
                    ? _peripherals.add(offer.name)
                    : _peripherals.remove(offer.name),
              ),
            ),
        ],
      ),
      if (board?.uartPins ?? false) ...[
        title('Console'),
        DropdownButtonFormField<String>(
          key: const ValueKey('console'),
          initialValue: _console ?? '',
          items: const [
            DropdownMenuItem(value: '', child: Text('Padrão da base')),
            DropdownMenuItem(value: 'jtag', child: Text('JTAG (sem pinos)')),
            DropdownMenuItem(
              value: 'pinos',
              child: Text('UART nos pinos da placa'),
            ),
          ],
          onChanged: (v) => setState(() => _console = v == '' ? null : v),
        ),
      ],
      title('Projeto'),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Preparar a compilação de programas em C'),
        value: _software,
        onChanged: (v) => setState(() => _software = v ?? true),
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Gerar o hardware ao criar'),
        value: _generate,
        onChanged: (v) => setState(() => _generate = v ?? true),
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
      ...switch (_step) {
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
              onPressed: () => _goTo(d, _step + 1),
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

  String _boardSummary(BoardInfo board) {
    final io = [
      for (final e in board.io.entries)
        if (e.value is Map) '${e.key}: ${(e.value as Map)['count']}',
    ];
    return [
      '${board.family} · ${board.device}',
      if (io.isNotEmpty) io.join(' · '),
      if (board.memories.isNotEmpty)
        'memórias: ${board.memories.keys.join(', ')}',
    ].join('\n');
  }

  /// Os campos de tamanho, com o padrão que o `describe` informa.
  List<Widget> _memoryFields(
    BaseDescription d,
    BoardInfo? board,
    TargetInfo? target,
  ) {
    final defaults = board?.defaults ?? target?.defaults ?? const {};
    Object? at(String a, String b) {
      final node = defaults[a];
      return node is Map ? node[b] : null;
    }

    final memory = defaults['memory'];
    Object? size(String side, String flat) {
      if (memory is Map && memory[side] is Map) {
        return (memory[side] as Map)['size_bytes'];
      }
      return defaults[flat];
    }

    String hint(Object? value) =>
        value == null ? 'padrão da base' : 'padrão: $value';

    Widget field(
      String key,
      TextEditingController c,
      String label,
      Object? value, [
      int? multiple,
    ]) => Expanded(
      child: TextField(
        key: ValueKey(key),
        controller: c,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint(value),
          floatingLabelBehavior: FloatingLabelBehavior.always,
          helperText: multiple == null ? null : 'múltiplo de $multiple bytes',
        ),
      ),
    );

    return [
      Row(
        children: [
          field(
            'rom',
            _rom,
            'ROM (FLASH)',
            size('instructions', 'rom_bytes'),
            d.romMultiple,
          ),
          const SizedBox(width: 8),
          field('ram', _ram, 'RAM', size('data', 'ram_bytes'), d.ramMultiple),
        ],
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          field(
            'icache',
            _icache,
            'Cache de instruções (bits)',
            at('cache', 'icache_bits') ?? defaults['icache_bits'],
          ),
          const SizedBox(width: 8),
          field(
            'dcache',
            _dcache,
            'Cache de dados (bits)',
            at('cache', 'dcache_bits') ?? defaults['dcache_bits'],
          ),
        ],
      ),
    ];
  }
}
