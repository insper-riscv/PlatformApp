import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../app_state.dart';
import '../memory_model.dart';
import '../peripherals.dart';
import '../profile_matrix.dart';
import '../project_folder.dart';
import '../tools.dart';
import '../software.dart';
import '../yaml_text.dart';
import 'editor_page.dart';
import 'memory_editor.dart';
import 'profile_picker.dart';
import 'settings_page.dart';

enum _Mode { create, open }

/// Onde o projeto roda: numa placa FPGA ou só em simulação.
enum _Target { board, simulation }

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
  final _addr = TextEditingController(text: '32');
  MemoryModel? _model;
  BoardInfo? _boardInfo;
  List<PeripheralInstance> _instances = [];
  Map<PeripheralInstance, TextEditingController> _addrCtl = {};
  bool _coreResolved = false;
  MemoryDraft? _mem;
  String _memOriginal = '';

  /// O tamanho da memória de inicialização como foi digitado.
  String _bootText = '4K';

  _Mode _mode = _Mode.create;
  _Target _target = _Target.board;
  int _step = 0;
  String _profile = 'rv32i';
  Set<String> _extras = {};
  String? _board;
  String _log = '';
  bool _working = false;
  SoftwareLanguage _software = SoftwareLanguage.hardware;

  AppState get _s => widget.state;

  @override
  void initState() {
    super.initState();
    // Primeira abertura: baixa os dados da main sem o usuário pedir.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _s.ensureCache().then((_) => _notifyUpdates()),
    );
  }

  /// Aviso ao abrir o app: diz se há atualização e, se houver, deixa
  /// baixá-la com um clique, sem entrar em Configurações.
  void _notifyUpdates() {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final pending = <String>[
      if (_s.cacheOutdated) 'dados da main',
      if (_s.imageLocal == null && _s.imageRemote != null)
        'imagem dev_tools (não baixada)',
      if (_s.imageOutdated) 'imagem dev_tools',
    ];
    final unknown = _s.cacheRemote == null && _s.imageRemote == null;
    messenger.hideCurrentSnackBar();
    if (pending.isNotEmpty) {
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          width: 520,
          duration: const Duration(seconds: 30),
          showCloseIcon: true,
          content: Text('Atualização disponível: ${pending.join(' e ')}.'),
          action: SnackBarAction(
            label: 'Atualizar agora',
            onPressed: () async {
              await _s.updateAll();
              if (!mounted) return;
              messenger.showSnackBar(
                SnackBar(
                  behavior: SnackBarBehavior.floating,
                  width: 520,
                  content: Text(
                    _s.cacheOutdated || _s.imageOutdated
                        ? 'A atualização falhou. Veja os detalhes em Configurações.'
                        : 'Tudo atualizado.',
                  ),
                ),
              );
            },
          ),
        ),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          width: 520,
          duration: const Duration(seconds: 5),
          content: Text(
            unknown
                ? 'Não foi possível verificar atualizações (sem conexão com o GitHub?).'
                : 'Tudo atualizado: dados da main e imagem dev_tools estão em dia.',
          ),
        ),
      );
    }
  }

  Future<void> _pick(TextEditingController c) async {
    final dir = await FilePicker.getDirectoryPath(
      dialogTitle: 'Escolher pasta',
    );
    if (dir == null) return;
    setState(() => c.text = dir);
    if (c == _projects) await _s.setProjects(dir);
  }

  /// Carrega os valores do molde da placa nos campos: memória, núcleo e
  /// periféricos.
  void _loadModel() {
    // Sem molde no formato novo para a placa, parte do molde padrão.
    final model = _board == null
        ? null
        : MemoryModel.forBoard(_s.cache.repo, _board!) ??
              MemoryModel.fromPlatform(defaultPlatformDoc());
    _boardInfo = _board == null ? null : BoardInfo.read(_s.cache.repo, _board!);
    _model = model;
    _coreResolved = false;
    if (model == null) return;
    _mem = MemoryDraft.fromDoc(model.doc);
    _memOriginal = jsonEncode(_mem!.toMemory());
    _bootText = sizeText(_mem!.bootBytes);
    _addr.text = '${model.addressBits}';
    // Periféricos do molde, como instâncias, no endereço que ele usa.
    for (final c in _addrCtl.values) {
      c.dispose();
    }
    _addrCtl = {};
    _instances = instancesOf(model.doc);
    for (final i in _instances) {
      _addrCtl[i] = TextEditingController(
        text: i.address == null ? '' : hex(i.address!),
      );
    }
  }

  /// Resolve o núcleo do molde (perfil e extras) assim que a matriz de
  /// perfis do Tools chega; antes disso o seletor mostra "carregando".
  void _ensureCore() {
    final matrix = _s.matrix;
    final model = _model;
    if (_coreResolved || matrix == null || model == null) return;
    _coreResolved = true;
    final r = coreToPicker(model.core, matrix);
    if (r == null) return;
    _profile = r.profile;
    _extras = r.extras;
  }

  /// O molde exige o periférico (a seção `interrupts` pede o CLINT e o PLIC).
  String? _periphRequiredBy(String kind) {
    final interrupts = _model?.doc['interrupts'];
    if (interrupts is! Map) return null;
    if (kind == 'clint') return 'A seção interrupts do molde pede o CLINT.';
    if (kind == 'plic' && interrupts['plic'] != null) {
      return 'A seção interrupts do molde pede o PLIC.';
    }
    return null;
  }

  int get _bitsNow => int.tryParse(_addr.text.trim()) ?? 32;

  /// O problema de cada instância (nome → mensagem): endereço e, para as que
  /// usam pinos da placa, o agrupamento.
  Map<String, String> get _periphProblems {
    final plan = _plan;
    final board = _boardInfo;
    if (_model == null || plan == null) return {};
    final problems = checkPeripherals(
      _instances,
      _bitsNow,
      segmentsOf(plan.memory),
    );
    if (board != null) {
      for (final i in _instances) {
        final role = i.kind == 'seg_display'
            ? 'display'
            : (kindOf(i.kind)?.roles.isNotEmpty ?? false ? i.role : null);
        if (role == null || !boardHas(i.kind, i.role, board)) continue;
        final g = groupsProblem(i.groups, roleCount(role, board));
        if (g != null) problems.putIfAbsent(i.name, () => g);
      }
      pinConflicts(
        _instances,
        board,
      ).forEach((k, v) => problems.putIfAbsent(k, () => v));
      busProblems(
        _instances,
        board,
      ).forEach((k, v) => problems.putIfAbsent(k, () => v));
    }
    return problems;
  }

  /// XLEN da base escolhida: 64 em RV64, 32 em RV32.
  int get _xlen => _profile.startsWith('rv64') ? 64 : 32;

  /// O mapa com as escolhas da página Memória, ou null se não há molde.
  MemoryPlan? get _plan {
    final m = _model;
    if (m == null) return null;
    return planMemory(m.doc, memory: _mem?.toMemory());
  }

  /// O endereço é menor que o XLEN: o AccessFaults é obrigatório. Liga a
  /// extensão (com o que ela inclui) se ainda não está ligada.
  bool get _accessFaultsForced {
    final matrix = _s.matrix;
    if (matrix == null || _bitsNow >= _xlen) return false;
    if (!_hasAccessFaults) {
      final fixed = enableExtra(matrix, _profile, _extras, 'AccessFaults');
      if (fixed != null) {
        _profile = fixed.profile;
        _extras = fixed.extras;
      }
    }
    return _hasAccessFaults;
  }

  bool get _hasAccessFaults =>
      _extras.any((e) => e.toLowerCase() == 'accessfaults');

  /// O que impede criar com a memória escolhida, ou null se está certo.
  String? get _memoryProblem {
    final plan = _plan;
    if (plan == null) return null;
    final boot = _bootText.trim().isEmpty ? null : bootSizeProblem(_bootText);
    if (boot != null) return 'Memória de inicialização: $boot';
    if (plan.error != null) return plan.error;
    return MemoryModel.checkAddressBits(
      int.tryParse(_addr.text.trim()),
      needed: _neededBits(plan),
      xlen: _xlen,
      accessFaults: true,
    );
  }

  /// O mínimo de bits com o bit mais significativo separando memória (baixo)
  /// de periféricos (alto): sempre um a mais que a memória sozinha pede.
  int _neededBits(MemoryPlan plan) {
    final memEnd = segmentsOf(plan.memory)
        .fold<int>(0, (a, s) => s.base + s.bytes > a ? s.base + s.bytes : a);
    final windows = [
      for (final i in _instances) windowBytes(evalBytes(i.size) ?? 16),
    ];
    return compactAddressMap(memEnd, windows).bits;
  }

  Future<void> _create() async {
    final name = slugify(_name.text);
    final projects = _projects.text.trim();
    if (!validName(name)) {
      setState(
        () => _log = 'Nome inválido: use letras e números, e comece por uma letra (ex.: Minha Placa).',
      );
      return;
    }
    if (_board == null) {
      setState(() => _log = 'Escolha a placa.');
      return;
    }
    if (projects.isEmpty) {
      setState(() => _log = 'Escolha a pasta onde o projeto será criado.');
      return;
    }
    final matrix = _s.matrix;
    if (matrix != null && !matrix.supported(_profile)) {
      setState(
        () => _log = 'O Tools ainda não aceita RV64: na página Core, escolha uma base RV32.',
      );
      return;
    }
    // Com menos bits de endereço que o XLEN, o Tools exige AccessFaults
    // (V-A5): o app liga a extensão, com o que ela inclui, sem perguntar.
    final bits = int.tryParse(_addr.text.trim());
    if (matrix != null && bits != null && bits < _xlen && !_hasAccessFaults) {
      final fixed = enableExtra(matrix, _profile, _extras, 'AccessFaults');
      if (fixed == null) {
        setState(
          () => _log =
              'Com $bits bits de endereço o núcleo precisa de AccessFaults, '
              'e esta combinação de extensões não permite. Mude o núcleo na página Core.',
        );
        return;
      }
      _profile = fixed.profile;
      _extras = fixed.extras;
    }
    if (_existingProject != null) {
      setState(() => _log = _existingText!);
      return;
    }
    final softwareProblem = softwareProfileProblem(_software, _profile);
    if (softwareProblem != null) {
      setState(() => _log = softwareProblem);
      return;
    }
    await _s.setProjects(projects);
    final folder = p.join(projects, name);
    final repo = p.join(folder, 'Insper-RISC-V');
    final existed = Directory(folder).existsSync();
    setState(() {
      _working = true;
      _log = 'Copiando os dados para $folder…';
    });
    final copy = await _s.cache.copyTo(repo);
    if (!copy.ok) {
      setState(() {
        _working = false;
        _log = 'Não foi possível copiar os dados.\n${copy.out}${copy.err}';
      });
      return;
    }
    setState(() => _log = 'Criando a plataforma pelo Tools…');
    final r = await createHardware(folder, repo, [
      'new-project', '--new', _name.text.trim(), '--board', _board!,
      '--repo', repo,
      if (_s.matrix != null) ...['--profile', _profile],
      // O Tools reposiciona as palavras reservadas e os bancos da FLASH
      // quando o tamanho muda; o resto da memória o app grava depois.
      if (_sizeArg(_mem?.instructions.firstOrNull?.size ?? '', _model?.rom)
          case final v?) ...[
        '--rom',
        v,
      ],
      if (_sizeArg(_mem?.data.firstOrNull?.size ?? '', _model?.ram)
          case final v?) ...[
        '--ram',
        v,
      ],
      '--no-generate',
    ], _s.runner);
    if (!r.ok) {
      // A pasta estava ausente ou vazia (a checagem acima garante): sai só o que esta execução escreveu.
      try {
        removeFailedProject(folder, existed: existed);
      } on FileSystemException {
        // Fica para o usuário apagar.
      }
    }
    if (!mounted) return;
    if (!r.ok) {
      setState(() {
        _working = false;
        _log = '${r.out}${r.err}';
      });
      return;
    }
    if (!_postCreate(folder)) {
      setState(() => _working = false);
      return;
    }
    if (_software != SoftwareLanguage.hardware) {
      setState(
        () => _log =
            'Criando projeto ${_software.label} e drivers da plataforma…',
      );
      final result = await createSoftware(
        Project.open(folder),
        _software,
        _s.runner,
      );
      if (!mounted) return;
      if (!result.ok) {
        setState(() {
          _working = false;
          _log =
              'O hardware foi preservado, mas o software não foi criado.\n${result.out}${result.err}';
        });
        return;
      }
    }
    setState(() {
      _working = false;
      _log = _software == SoftwareLanguage.hardware
          ? '${r.out}${r.err}'
          : 'Hardware, projeto ${_software.label} e drivers criados em $folder.';
    });
    _openFolder(folder);
  }

  /// Tamanho a passar ao `new-project`: só se o usuário mudou o do molde.
  String? _sizeArg(String typed, String? model) {
    final v = typed.trim();
    return v.isEmpty || v == model ? null : v;
  }

  /// O `new-project` só recebe perfil, tamanhos e caches: o resto das
  /// escolhas (núcleo com os extras, largura do endereço, memória de
  /// inicialização e periféricos) o app grava no `platform.yaml` recém-criado.
  bool _postCreate(String folder) {
    try {
      final file = File(Project.open(folder).platformFile);
      final yaml = YamlText(file.readAsStringSync());
      final doc = yaml.parse();
      final matrix = _s.matrix;
      // Núcleo: tipo, base e extensões (as da matriz mais os extras).
      Map<String, dynamic>? core;
      if (matrix != null) {
        core = coreFromPicker(_profile, _extras, matrix);
        if (core != null) yaml.replaceBlock('core', emitLines(core, 2));
      }
      final bits = int.tryParse(_addr.text.trim());
      final currentBits = doc['address_bits'] is int
          ? doc['address_bits'] as int
          : 32;
      if (bits != null && bits != currentBits) {
        yaml.setOrAppendTop('address_bits', '$bits');
      }
      // Memória: reescreve o bloco com os segmentos escolhidos (internos ou
      // externos, quantos forem) e leva junto a entrada e os bancos da FLASH.
      final draft = _mem;
      if (draft != null && jsonEncode(draft.toMemory()) != _memOriginal) {
        final plan = planMemory(doc, memory: draft.toMemory());
        if (plan.error != null) throw FormatException(plan.error!);
        applyPlan(yaml, doc, plan);
      }
      // O new-project pode começar sem periféricos: grave sempre a seleção.
      final board = _boardInfo;
      if (board != null) {
        applyPeripherals(yaml, doc, _instances, board);
      }
      // Confere que o arquivo continua válido e traz o que foi pedido.
      final check = yaml.parse();
      if (core != null) {
        final written = {
          for (final e
              in ((check['core'] as Map?)?['extensions'] as List?) ?? const [])
            '$e',
        };
        if (!written.containsAll({
          for (final e in core['extensions'] as List) '$e',
        })) {
          throw const FormatException('falha ao gravar o bloco core');
        }
      }
      if (bits != null && (check['address_bits'] ?? 32) != bits) {
        throw const FormatException('falha ao gravar address_bits');
      }
      file.writeAsStringSync(yaml.text);
      return true;
    } on Exception catch (e) {
      setState(
        () => _log =
            'Projeto criado, mas parte das escolhas não pôde ser gravada: $e',
      );
      return false;
    }
  }

  void _openFolder(String folder) {
    try {
      final project = Project.open(folder);
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => EditorPage(
            project: project,
            runner: _s.runner,
            matrix: _s.matrix,
          ),
        ),
      );
    } on FormatException catch (e) {
      setState(() => _log = e.message);
    }
  }

  // ---- interface --------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Platform App'),
        actions: [
          IconButton(
            tooltip: dark ? 'Tema claro' : 'Tema escuro',
            icon: Icon(dark ? Icons.light_mode : Icons.dark_mode),
            onPressed: () =>
                _s.setTheme(dark ? ThemeMode.light : ThemeMode.dark),
          ),
          IconButton(
            tooltip: 'Configurações',
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => SettingsPage(state: _s)),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListenableBuilder(
        listenable: _s,
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (!_s.cacheReady) _preparing(),
                _projectCard(),
                if (_working) const LinearProgressIndicator(),
                if (_log.isNotEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: SelectableText(
                        _log,
                        style: const TextStyle(fontFamily: 'monospace'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Aviso enquanto os dados da main ainda não estão no computador.
  Widget _preparing() => Card(
    margin: const EdgeInsets.only(bottom: 16),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_s.busy) ...[
            Text(_s.message),
            const SizedBox(height: 8),
            const LinearProgressIndicator(),
          ] else ...[
            Text(
              _s.message.isEmpty
                  ? 'Os dados do Insper-RISC-V ainda não foram baixados.'
                  : _s.message,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: _s.sync,
                child: const Text('Tentar de novo'),
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _projectCard() {
    final ready = _s.cacheReady;
    return Opacity(
      opacity: ready ? 1 : 0.45,
      child: IgnorePointer(
        ignoring: !ready,
        child: _card('Projeto', [
          SegmentedButton<_Mode>(
            segments: const [
              ButtonSegment(
                value: _Mode.create,
                label: Text('Criar novo'),
                icon: Icon(Icons.add),
              ),
              ButtonSegment(
                value: _Mode.open,
                label: Text('Abrir existente'),
                icon: Icon(Icons.folder_open),
              ),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
          const SizedBox(height: 16),
          if (_mode == _Mode.open) ..._openForm() else ..._createForm(),
        ]),
      ),
    );
  }

  List<Widget> _openForm() => [
    const Text(
      'Escolha a pasta de um projeto que já tem o arquivo project.yaml.',
    ),
    const SizedBox(height: 8),
    _pathRow(_openPath, 'Pasta do projeto', save: false),
    const SizedBox(height: 12),
    Align(
      alignment: Alignment.centerRight,
      child: FilledButton(
        onPressed: () => _openFolder(_openPath.text.trim()),
        child: const Text('Abrir'),
      ),
    ),
  ];

  static const _stepTitles = [
    'Início',
    'Core',
    'Memória básica',
    'Periféricos',
  ];

  /// Criar projeto em três páginas: 1 Início, 2 Core, 3 Memória básica.
  List<Widget> _createForm() {
    _ensureCore();
    final last = _step == _stepTitles.length - 1;
    return [
      Row(
        children: [
          for (var i = 0; i < _stepTitles.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            ChoiceChip(
              label: Text('${i + 1}  ${_stepTitles[i]}'),
              selected: i == _step,
              onSelected: (_) => _goTo(i),
            ),
          ],
        ],
      ),
      const SizedBox(height: 16),
      ...switch (_step) {
        0 => _stepStart(),
        1 => _stepCore(),
        2 => _stepMemory(),
        _ => _stepPeripherals(),
      },
      const SizedBox(height: 16),
      Row(
        children: [
          if (_step > 0)
            OutlinedButton(
              onPressed: () => setState(() => _step--),
              child: const Text('Voltar'),
            ),
          const Spacer(),
          if (!last)
            FilledButton(onPressed: _next, child: const Text('Próximo'))
          else
            FilledButton(
              onPressed:
                  _working ||
                      _target == _Target.simulation ||
                      _memoryProblem != null ||
                      _periphProblems.isNotEmpty
                  ? null
                  : _create,
              child: const Text('Criar projeto'),
            ),
        ],
      ),
    ];
  }

  /// Confere a página 1 antes de seguir para o Core.
  void _next() => _goTo(_step + 1);

  /// O aviso de pasta ocupada: um projeto ou qualquer outro conteúdo.
  String? get _existingText {
    final folder = _existingProject;
    if (folder == null) return null;
    return File(p.join(folder, 'project.yaml')).existsSync()
        ? 'Já existe um projeto em $folder. Escolha outro nome ou outra pasta.'
        : 'A pasta $folder já existe e não está vazia. Escolha outro nome ou outra pasta.';
  }

  /// A pasta do projeto, se já está ocupada: o app só cria em pasta ausente ou vazia.
  String? get _existingProject {
    final name = slugify(_name.text);
    final projects = _projects.text.trim();
    if (!validName(name) || projects.isEmpty) return null;
    final folder = p.join(projects, name);
    return folderTaken(folder) ? folder : null;
  }

  /// O que falta na página 1 (Início) para seguir, ou null se está completa.
  String? get _startProblem {
    if (_existingProject != null) {
      return _existingText!;
    }
    if (!validName(slugify(_name.text))) {
      return 'Nome inválido: use letras e números, e comece por uma letra (ex.: Minha Placa).';
    }
    if (_projects.text.trim().isEmpty) {
      return 'Escolha a pasta onde o projeto será criado.';
    }
    if (_target == _Target.board && _board == null) return 'Escolha a placa.';
    return null;
  }

  /// Vai para a página [target]. Para frente, a página 1 precisa estar
  /// completa; para trás, vai direto.
  void _goTo(int target) {
    if (target < 0 || target >= _stepTitles.length) return;
    if (target > _step && _startProblem != null) {
      setState(() => _log = _startProblem!);
      return;
    }
    setState(() {
      _log = '';
      _step = target;
    });
  }

  List<Widget> _stepStart() {
    final catalog = _s.catalog;
    final info = _board == null ? null : BoardInfo.read(_s.cache.repo, _board!);
    return [
      _pathRow(_projects, 'Criar em (pasta)'),
      const SizedBox(height: 12),
      TextField(
        controller: _name,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: 'Nome do projeto',
          helperText: _name.text.trim().isEmpty
              ? null
              : slugify(_name.text).isEmpty
              ? 'Use letras, números, espaços, hífen e sublinhado, e comece por uma letra.'
              : 'Pasta e plataforma: ${slugify(_name.text)}',
          helperMaxLines: 2,
          errorText: _existingProject == null ? null : _existingText,
          errorMaxLines: 2,
        ),
      ),
      const SizedBox(height: 12),
      SoftwareLanguagePicker(
        value: _software,
        onChanged: _working
            ? null
            : (value) => setState(() => _software = value),
      ),
      if (_software != SoftwareLanguage.hardware)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'Inclui código inicial, drivers da plataforma, VS Code e Dev Container.',
          ),
        ),
      const SizedBox(height: 12),
      SegmentedButton<_Target>(
        segments: const [
          ButtonSegment(
            value: _Target.board,
            label: Text('Placa FPGA'),
            icon: Icon(Icons.memory),
          ),
          ButtonSegment(
            value: _Target.simulation,
            label: Text('Simulação'),
            icon: Icon(Icons.science),
          ),
        ],
        selected: {_target},
        onSelectionChanged: (s) => setState(() => _target = s.first),
      ),
      const SizedBox(height: 12),
      if (_target == _Target.simulation)
        Text(
          'Simulação roda no dev_tools (GHDL, cocotb, Spike), sem placa. '
          'Criar um projeto de simulação por aqui depende do Tools: o '
          'new-project só aceita placa, e ainda não existe a opção --simulation. '
          'Enquanto isso, a aba Simulação do editor funciona em projetos já criados.',
          style: TextStyle(color: Theme.of(context).colorScheme.secondary),
        )
      else
        DropdownButtonFormField<String>(
          initialValue: catalog.boards.contains(_board) ? _board : null,
          decoration: const InputDecoration(labelText: 'Placa'),
          items: [
            for (final b in catalog.boards)
              DropdownMenuItem(value: b, child: Text(b)),
          ],
          onChanged: (v) => setState(() {
            _board = v;
            _loadModel();
          }),
        ),
      if (info != null && _target == _Target.board)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            '${info.name} · ${info.family} · ${info.device}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      if (info != null && _target == _Target.board) _featureList(info),
    ];
  }

  /// O que a placa tem, com o pino real de cada recurso (do `pins.yaml`). Os
  /// que o Tools já sabe gerar vêm cheios; os demais existem na placa, mas
  /// ainda não viram periférico do SoC.
  Widget _featureList(BoardInfo info) {
    final features = boardFeatures(info);
    if (features.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final f in features)
            Tooltip(
              message: f.supported
                  ? 'Disponível como periférico do SoC.'
                  : 'Existe na placa e não é um periférico do SoC.',
              child: Chip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  f.detail == null ? f.label : '${f.label} · ${f.detail}',
                ),
                backgroundColor: f.supported
                    ? scheme.onSurface.withValues(alpha: 0.10)
                    : null,
                side: BorderSide(
                  color: scheme.onSurface.withValues(
                    alpha: f.supported ? 0.35 : 0.7,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _stepCore() {
    // Antes de ler _profile e _extras: liga o AccessFaults e o Zicsr se o addr_t pede.
    final accessFaults = _accessFaultsForced;
    return [
      if (_s.matrix == null && _s.matrixFailed) ...[
        const Text(
          'O Tools não respondeu com os perfis válidos. Confira o Docker e a imagem dev_tools '
          '(em Configurações) e tente de novo.',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _s.retryMatrix,
            child: const Text('Tentar de novo'),
          ),
        ),
      ] else if (_s.matrix == null)
        const Text('Carregando os perfis válidos do Tools…')
      else
        CorePicker(
          matrix: _s.matrix!,
          profile: _profile,
          extras: _extras,
          forced: {
            if (accessFaults)
              'AccessFaults':
                  'O endereço de $_bitsNow bits é menor que o XLEN ($_xlen): a especificação ISA exige AccessFaults.',
          },
          onChanged: (profile, extras) => setState(() {
            _profile = profile;
            _extras = extras;
          }),
        ),
    ];
  }

  /// Página 4: os periféricos do SoC como instâncias. Cada uma tem nome,
  /// tipo e endereço próprios, e as que usam pinos mostram os pinos reais.
  List<Widget> _stepPeripherals() {
    final theme = Theme.of(context);
    final board = _boardInfo;
    final problems = _periphProblems;
    if (_model == null || board == null) {
      return [
        const Text(
          'Escolha uma placa na página 1 para configurar os periféricos.',
        ),
      ];
    }
    return [
      Row(
        children: [
          Expanded(
            child: Text(
              'Cada periférico é uma instância com nome e endereço próprios, em hexadecimal. '
              'Pode haver várias de cada tipo, menos CLINT e PLIC (um só cada).',
              style: theme.textTheme.bodySmall,
            ),
          ),
          const SizedBox(width: 12),
          PopupMenuButton<({String kind, String? role})>(
            tooltip: 'Adicionar periférico',
            onSelected: (v) =>
                setState(() => _addInstance(v.kind, v.role, board)),
            itemBuilder: (_) => [
              for (final entry in _addableKinds(board))
                PopupMenuItem(
                  value: (kind: entry.kind, role: entry.role),
                  child: Text(entry.label),
                ),
            ],
            child: const Chip(
              avatar: Icon(Icons.add, size: 18),
              label: Text('Adicionar periférico'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (_instances.isEmpty)
        const Text('Nenhum periférico. Use "Adicionar periférico".'),
      if (problems.values.any((m) => m.contains('espaço'))) _addrBusBanner(),
      for (final inst in _instances)
        _instanceTile(inst, board, problems[inst.name]),
      if (!_extras.contains('Interrupts') &&
          _instances.any((i) => i.kind == 'clint' || i.kind == 'plic'))
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'CLINT e PLIC só têm efeito no núcleo com a extensão Interrupts (página Core).',
            style: theme.textTheme.bodySmall,
          ),
        ),
    ];
  }

  /// Os tipos que a placa permite adicionar, com o rótulo do menu (o `gpio`
  /// vira uma entrada por papel que a placa tem: LEDs, chaves, botões).
  List<({String kind, String? role, String label})> _addableKinds(
    BoardInfo board,
  ) {
    const roleTitle = {
      'leds': 'LEDs',
      'switches': 'Chaves',
      'keys': 'Botões',
      'display': '7-Seg',
    };
    final out = <({String kind, String? role, String label})>[];
    for (final k in peripheralKinds) {
      // CLINT e PLIC são únicos: some do menu se já existe.
      final slot = fixedName(k.kind);
      if (slot != null && _instances.any((i) => fixedName(i.kind) == slot)) {
        continue;
      }
      final ext = externalOf(k.kind);
      if (ext != null &&
          _instances
                  .where((i) => externalOf(i.kind)?.role == ext.role)
                  .length >=
              busCount(ext.role, board)) {
        continue;
      }
      // O display se adiciona só como GPIO (7-Seg); o seg_display continua lido de projetos que já o têm.
      if (k.kind == 'seg_display') continue;
      // O controlador da FLASH pertence à memória (FLASH), não a esta lista de periféricos.
      if (k.kind == 'flash_ctrl') continue;
      // A UART se adiciona uma vez só; o meio (pinos ou JTAG) se escolhe no cartão.
      if (k.kind == 'uart_pins' || k.kind == 'uart_jtag') continue;
      if (k.kind == 'gpio') {
        for (final role in k.roles) {
          if (boardHas('gpio', role, board)) {
            out.add((
              kind: 'gpio',
              role: role,
              label: 'GPIO · ${roleTitle[role]}',
            ));
          }
        }
      } else if (boardHas(k.kind, null, board)) {
        out.add((
          kind: k.kind,
          role: null,
          label: k.kind == 'uart' ? 'UART' : k.title,
        ));
      }
    }
    return out;
  }

  void _addInstance(String kind, String? role, BoardInfo board) {
    final baseName = kind;
    if (kind == 'uart') {
      // Só há uma UART no SoC; os pinos só existem se a placa os tem.
      kind = board.uart.isNotEmpty ? 'uart_pins' : 'uart_jtag';
    }
    final def = kindOf(kind)!;
    final inst = PeripheralInstance(
      name: nextName(baseName, role, _instances.map((i) => i.name)),
      kind: kind,
      address: null,
      size: def.defaultSize,
      role: role ?? (kind == 'seg_display' ? 'display' : null),
      groups: def.roles.isNotEmpty ? 'all' : null,
      extra: externalExtra(kind, const {}),
    );
    inst.size = sizeFor(inst, board);
    _instances.add(inst);
    _fitAddress(inst);
    _addrCtl[inst] = TextEditingController(text: hex(inst.address!));
  }

  /// Aviso na página de periféricos quando um endereço passa do espaço de addr_t:
  /// muda a largura ali mesmo, sem voltar à página de memória.
  Widget _addrBusBanner() {
    final theme = Theme.of(context);
    final plan = _plan;
    final bits = plan == null ? _bitsNow : _neededBits(plan);
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.colorScheme.error),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Icon(Icons.error_outline, color: theme.colorScheme.error),
            Text(
              'Um periférico passa do espaço de $_bitsNow bits do addr_t.',
              style: theme.textTheme.bodyMedium,
            ),
            FilledButton.icon(
              onPressed: _minimizeAddressBus,
              icon: const Icon(Icons.lightbulb_outline),
              label: Text('Ajustar para $bits bits'),
            ),
          ],
        ),
      ),
    );
  }

  /// Dica da lâmpada: a menor largura de addr_t, com a memória embaixo e
  /// os periféricos empacotados na metade de cima.
  void _minimizeAddressBus() {
    final plan = _plan;
    if (plan == null) return;
    final memEnd = segmentsOf(plan.memory)
        .fold<int>(0, (a, s) => s.base + s.bytes > a ? s.base + s.bytes : a);
    final windows = [
      for (final i in _instances) windowBytes(evalBytes(i.size) ?? 16),
    ];
    final map = compactAddressMap(memEnd, windows);
    setState(() {
      _addr.text = '${map.bits}';
      for (var k = 0; k < _instances.length; k++) {
        _instances[k].address = map.bases[k];
        _addrCtl[_instances[k]]?.text = hex(map.bases[k]);
      }
    });
  }

  void _removeInstance(PeripheralInstance inst) {
    _instances.remove(inst);
    _addrCtl.remove(inst)?.dispose();
  }

  /// Se o endereço da instância não está alinhado à janela ou colide com
  /// outra janela ou com as memórias, escolhe um livre.
  void _fitAddress(PeripheralInstance inst) {
    final plan = _plan;
    final segments = plan == null
        ? <({String name, int base, int bytes})>[]
        : segmentsOf(plan.memory);
    final window = windowBytes(evalBytes(inst.size) ?? 16);
    final others = [
      for (final o in _instances)
        if (o != inst && o.address != null)
          (
            base: o.address!,
            end: o.address! + windowBytes(evalBytes(o.size) ?? 16),
          ),
    ];
    final current = inst.address;
    final clash =
        current == null ||
        current % window != 0 ||
        others.any((o) => current < o.end && o.base < current + window) ||
        segments.any(
          (s) => current < s.base + s.bytes && s.base < current + window,
        );
    if (clash) {
      inst.address = suggestAddress(window, _bitsNow, others, segments);
      _addrCtl[inst]?.text = hex(inst.address!);
    }
  }

  /// Título da lista de pinos: o display diz quantos dígitos e quantos pinos.
  String _pinsTitle(
    PeripheralInstance inst,
    List<({String signal, String pin})> pins,
  ) {
    if (inst.kind != 'seg_display') {
      return 'Pinos reais da placa (${pins.length})';
    }
    final digits = groupPins('display', pins).length;
    return 'Pinos reais da placa: $digits displays, ${pins.length} pinos (${digits == 0 ? 0 : pins.length ~/ digits} segmentos cada)';
  }

  /// Dá ao grupo [gi] um endereço próprio: tira o grupo da instância e o
  /// torna outra instância (`NOME_2`), com a sua base e o seu tamanho.
  void _splitGroup(
    PeripheralInstance inst,
    int gi,
    List<List<int>> groups,
    BoardInfo board,
  ) {
    setState(() {
      final taken = {for (final i in _instances) i.name};
      var k = gi + 1;
      var name = '${inst.name}_$k';
      while (taken.contains(name)) {
        k++;
        name = '${inst.name}_$k';
      }
      final moved = PeripheralInstance(
        name: name,
        kind: inst.kind,
        address: null,
        size: inst.size,
        role: inst.role,
        groups: [
          [...groups[gi]],
        ],
      );
      moved.size = sizeFor(moved, board);
      inst.groups = [
        for (var j = 0; j < groups.length; j++)
          if (j != gi) [...groups[j]],
      ];
      inst.size = sizeFor(inst, board);
      _fitAddress(inst);
      _instances.insert(_instances.indexOf(inst) + 1, moved);
      _addrCtl[moved] = TextEditingController();
      _fitAddress(moved);
    });
  }

  /// Editor do agrupamento dos pinos de uma instância `gpio` ou `seg_display`.
  /// O agrupamento é explícito: cada grupo é uma lista de pinos e tem o seu
  /// registrador; o pino que não está em nenhum grupo fica desligado. "Todos
  /// juntos" e "Um por pino" são atalhos.
  Widget _groupsEditor(PeripheralInstance inst, BoardInfo board) {
    final theme = Theme.of(context);
    final role = inst.kind == 'seg_display' ? 'display' : inst.role;
    if (role == null) return const SizedBox.shrink();
    final n = roleCount(role, board);
    final isDisplay = inst.kind == 'seg_display';
    final unit = isDisplay ? 'dígitos' : 'pinos';
    final groups = expandGroups(inst.groups, n);
    final mode = inst.groups == 'all'
        ? 'all'
        : (inst.groups == 'solo' ? 'solo' : 'custom');
    final used = {for (final g in groups) ...g};
    final off = [
      for (var k = 0; k < n; k++)
        if (!used.contains(k)) k,
    ];

    void commit(Object? next) => setState(() {
      inst.groups = next;
      inst.size = sizeFor(inst, board);
      _fitAddress(inst);
    });

    String label(int k) {
      if (isDisplay) return 'HEX$k';
      final signals = expandSignals(board.io[role] ?? '');
      return signals.firstWhere((s) => s.endsWith('[$k]'), orElse: () => '$k');
    }

    String? pinOf(int k) {
      if (isDisplay) return null;
      final signal = label(k);
      return board.pins
          .where((p) => p.name == signal)
          .map((p) => p.pin)
          .firstOrNull;
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isDisplay
                ? 'Dígitos ligados e seus registradores'
                : 'Pinos ligados e seus registradores',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            segments: [
              const ButtonSegment(value: 'all', label: Text('Todos juntos')),
              ButtonSegment(
                value: 'solo',
                label: Text(isDisplay ? 'Um por dígito' : 'Um por pino'),
              ),
              const ButtonSegment(
                value: 'custom',
                label: Text('Personalizado'),
              ),
            ],
            selected: {mode},
            onSelectionChanged: (s) {
              final next = s.first;
              // Personalizado parte vazio: um grupo sem pinos, e o usuário marca os que quer.
              commit(next == 'custom' ? [<int>[]] : next);
            },
          ),
          if (mode == 'custom') ...[
            const SizedBox(height: 8),
            for (var gi = 0; gi < groups.length; gi++)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  border: Border.all(color: theme.colorScheme.outline),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Grupo ${gi + 1}: ${groups[gi].isEmpty ? 'vazio' : groups[gi].map(label).join(', ')}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                        // Os registradores dos grupos são consecutivos a partir da base do bloco.
                        if (inst.address != null)
                          Text(
                            'Registrador em ${hex(inst.address! + gi * (isDisplay ? 4 : 64))}',
                            style: theme.textTheme.bodySmall,
                          ),
                        if (groups.length > 1 && groups[gi].isNotEmpty)
                          TextButton.icon(
                            onPressed: () =>
                                _splitGroup(inst, gi, groups, board),
                            icon: const Icon(Icons.call_split, size: 16),
                            label: const Text('Endereço próprio'),
                          ),
                        IconButton(
                          tooltip: 'Remover grupo',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => commit([
                            for (var j = 0; j < groups.length; j++)
                              if (j != gi) [...groups[j]],
                          ]),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (var k = 0; k < n; k++)
                          Tooltip(
                            message: pinOf(k) == null
                                ? label(k)
                                : '${label(k)} → ${pinOf(k)}',
                            child: FilterChip(
                              label: Text(
                                label(k),
                                style: theme.textTheme.bodySmall,
                              ),
                              visualDensity: VisualDensity.compact,
                              selected: groups[gi].contains(k),
                              // Um pino só pode estar em um grupo.
                              onSelected:
                                  !groups[gi].contains(k) && used.contains(k)
                                  ? null
                                  : (v) => commit([
                                      for (var j = 0; j < groups.length; j++)
                                        j == gi
                                            ? (v
                                                  ? [...groups[j], k]
                                                  : [...groups[j]..remove(k)])
                                            : [...groups[j]],
                                    ]),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => commit([
                    for (final g in groups) [...g],
                    <int>[],
                  ]),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Adicionar grupo'),
                ),
                if (off.isNotEmpty)
                  Text(
                    'Desligados: ${off.map(label).join(', ')}',
                    style: theme.textTheme.bodySmall,
                  )
                else
                  Text(
                    'Nenhum $unit desligado',
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _instanceTile(
    PeripheralInstance inst,
    BoardInfo board,
    String? problem,
  ) {
    final theme = Theme.of(context);
    final def = kindOf(inst.kind);
    final available = boardHas(inst.kind, inst.role, board);
    final required = _periphRequiredBy(inst.kind);
    final pins = pinsOf(inst, board);
    final note = !available
        ? 'A placa não tem esse recurso.'
        : required ?? def?.description ?? inst.kind;
    final usesPins = def != null && def.roles.isNotEmpty;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 170,
                  child: TextFormField(
                    key: ObjectKey(inst),
                    initialValue: inst.name,
                    decoration: const InputDecoration(
                      labelText: 'Nome',
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => inst.name = v.trim()),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        def?.title ?? inst.kind,
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        note,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: available ? null : theme.colorScheme.error,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 210,
                  child: TextField(
                    controller: _addrCtl[inst],
                    decoration: InputDecoration(
                      labelText: 'Endereço inicial (base)',
                      isDense: true,
                      errorText: problem,
                      errorMaxLines: 2,
                    ),
                    onChanged: (v) =>
                        setState(() => inst.address = parseAddress(v)),
                  ),
                ),
                IconButton(
                  tooltip: required != null
                      ? 'O molde exige este periférico'
                      : 'Remover',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: required != null
                      ? null
                      : () => setState(() => _removeInstance(inst)),
                ),
              ],
            ),
            if (const {'uart', 'uart_pins', 'uart_jtag'}.contains(inst.kind))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                  width: 190,
                  child: DropdownButtonFormField<String>(
                    initialValue: inst.kind == 'uart_jtag'
                        ? 'uart_jtag'
                        : 'serial',
                    decoration: const InputDecoration(
                      labelText: 'Conexão',
                      isDense: true,
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'serial',
                        enabled:
                            board.uart.isNotEmpty || inst.kind == 'uart_pins',
                        child: const Text('Pinos'),
                      ),
                      DropdownMenuItem(
                        value: 'uart_jtag',
                        enabled: true,
                        child: const Text('JTAG'),
                      ),
                    ],
                    onChanged: (v) => setState(() {
                      inst.kind = v == 'uart_jtag' ? 'uart_jtag' : 'uart_pins';
                      inst.size = sizeFor(inst, board);
                      _fitAddress(inst);
                    }),
                  ),
                ),
              ),
            if (externalOf(inst.kind) case final ext?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (ext.variantField.isNotEmpty)
                      SizedBox(
                        width: 220,
                        child: DropdownButtonFormField<String>(
                          initialValue: '${inst.extra[ext.variantField]}',
                          decoration: InputDecoration(
                            labelText: ext.variantField == 'chip'
                                ? 'Chip'
                                : 'Tipo',
                            isDense: true,
                          ),
                          items: [
                            for (final v in ext.variants.entries)
                              DropdownMenuItem(
                                value: v.key,
                                child: Text(v.value.$1),
                              ),
                          ],
                          onChanged: (v) => setState(() {
                            inst.extra[ext.variantField] = v;
                            inst.size = sizeFor(inst, board);
                            _fitAddress(inst);
                          }),
                        ),
                      ),
                    for (final field in ext.fields)
                      if (field.isBool)
                        FilterChip(
                          label: Text(field.label),
                          selected: inst.extra[field.name] == true,
                          onSelected: (v) =>
                              setState(() => inst.extra[field.name] = v),
                        )
                      else
                        SizedBox(
                          width: 150,
                          child: TextFormField(
                            initialValue:
                                '${inst.extra[field.name] ?? field.initial}',
                            decoration: InputDecoration(
                              labelText: field.label,
                              isDense: true,
                            ),
                            keyboardType: TextInputType.number,
                            onChanged: (v) => inst.extra[field.name] =
                                int.tryParse(v) ?? field.initial,
                          ),
                        ),
                  ],
                ),
              ),
            if (usesPins && available) ...[
              if (inst.kind == 'gpio')
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: SizedBox(
                    width: 190,
                    child: DropdownButtonFormField<String>(
                      initialValue: inst.role,
                      decoration: const InputDecoration(
                        labelText: 'Pinos de',
                        isDense: true,
                      ),
                      items: [
                        for (final r in def.roles)
                          if (board.io.containsKey(r))
                            DropdownMenuItem(
                              value: r,
                              child: Text(
                                const {
                                      'leds': 'LEDs',
                                      'switches': 'Chaves',
                                      'keys': 'Botões',
                                      'display': '7-Seg',
                                    }[r] ??
                                    r,
                              ),
                            ),
                      ],
                      onChanged: (v) => setState(() {
                        inst.role = v;
                        inst.groups = 'all';
                        inst.size = sizeFor(inst, board);
                        _fitAddress(inst);
                      }),
                    ),
                  ),
                ),
              _groupsEditor(inst, board),
            ],
            if (pins.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  _pinsTitle(inst, pins),
                  style: theme.textTheme.bodySmall,
                ),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final group in groupPins(
                          inst.kind == 'seg_display' ? 'display' : null,
                          pins,
                        ))
                          Chip(
                            label: Text(
                              group.pins.length == 1
                                  ? '${group.pins.first.signal} → ${group.pins.first.pin}'
                                  : '${group.name} → ${group.pins.map((p) => p.pin).join('  ')}',
                              style: theme.textTheme.bodySmall,
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _stepMemory() {
    final theme = Theme.of(context);
    final plan = _plan;
    final problem = _memoryProblem;
    final needed = plan == null ? null : _neededBits(plan);
    return [
      Text(
        'Barramento de endereços (addr_t)',
        style: theme.textTheme.titleSmall,
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _addr,
        keyboardType: TextInputType.number,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: 'Largura do endereço, em bits',
          suffixIcon: IconButton(
            tooltip: 'Dica: menor barramento possível. A memória fica na metade de baixo e os periféricos são reagrupados na de cima (o bit mais significativo separa os dois).',
            icon: const Icon(Icons.lightbulb_outline),
            onPressed: _minimizeAddressBus,
          ),
          helperText: needed == null
              ? '16 bits até o XLEN da base (32 em RV32, 64 em RV64).'
              : '16 bits até o XLEN da base ($_xlen). Este mapa pede pelo menos $needed bits.',
        ),
      ),
      if (_bitsNow < _xlen)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Endereço de $_bitsNow bits (menor que o XLEN, $_xlen): o Tools exige a extensão AccessFaults, '
            'que faz um acesso fora do mapa dar falha de acesso. Ela será ligada no Core.',
            style: theme.textTheme.bodySmall,
          ),
        ),
      const SizedBox(height: 20),
      Text(
        'Memória de Inicialização (BOOT_MEMORY)',
        style: theme.textTheme.titleSmall,
      ),
      const SizedBox(height: 8),
      SizedBox(
        width: 260,
        child: SyncField(
          label: 'Tamanho (potência de 2: 512, 4K, 8K…)',
          value: _bootText,
          error: _bootText.trim().isEmpty ? null : bootSizeProblem(_bootText),
          onChanged: (v) => setState(() {
            _bootText = v;
            // Só um tamanho válido muda o rascunho; o inválido fica na tela com o erro.
            if (bootSizeProblem(v) == null) {
              _mem?.setBootBytes(evalBytes(v.trim())!);
            }
          }),
        ),
      ),
      const SizedBox(height: 20),
      if (_mem != null)
        MemoryLayoutEditor(
          draft: _mem!,
          board: _boardInfo,
          onChanged: () => setState(() {}),
        )
      else
        const Text(
          'Escolha uma placa na página 1 para configurar as memórias.',
        ),
      if (problem != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            problem,
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ),
    ];
  }

  Widget _card(String title, List<Widget> children) => Card(
    margin: const EdgeInsets.only(bottom: 16),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );

  Widget _pathRow(TextEditingController c, String label, {bool save = true}) =>
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: c,
              onChanged: save ? _s.setProjects : null,
              decoration: InputDecoration(labelText: label),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: () => _pick(c),
            icon: const Icon(Icons.folder_open),
            label: const Text('Escolher pasta…'),
          ),
        ],
      );
}
