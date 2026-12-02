import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../diagram.dart';
import '../memory_model.dart';
import '../peripherals.dart';
import '../profile_matrix.dart';
import '../tools.dart';
import '../software.dart';
import '../yaml_text.dart';
import 'memory_editor.dart';
import 'profile_picker.dart';
import 'table_editor.dart';

/// Editor do `platform.yaml` de um projeto: placa, núcleo, mapa de
/// memória, periféricos, relógios e geração.
class EditorPage extends StatefulWidget {
  const EditorPage({
    super.key,
    required this.project,
    required this.runner,
    this.matrix,
  });

  final Project project;
  final ToolsRunner runner;
  final ProfileMatrix? matrix;

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  late YamlText _yaml;
  BoardInfo? _board;
  String _log = '';
  bool _dirty = false;
  bool _busy = false;
  SoftwareLanguage _softwareLanguage = SoftwareLanguage.c;

  final _addr = TextEditingController();
  final _coreMhz = TextEditingController();
  final _memMhz = TextEditingController();
  final _entry = TextEditingController();
  bool _strict = false;

  /// O núcleo escolhido que o Tools ainda não aceita (RV64): fica só na tela.
  ({String profile, Set<String> extras})? _pendingCore;

  Project get _project => widget.project;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  /// Por que o `platform.yaml` não pôde ser lido; null com o arquivo em ordem.
  String? _loadError;

  void _reload() {
    try {
      _load();
      _loadError = null;
    } on Exception catch (e) {
      _loadError = '$e';
    } on TypeError catch (e) {
      _loadError = '$e';
    }
  }

  void _load() {
    _yaml = YamlText(File(_project.platformFile).readAsStringSync());
    _board = BoardInfo.read(_project.repo, _project.board);
    final doc = _yaml.parse();

    final clocks = (doc['clocks'] as Map?) ?? {};
    _addr.text = '${doc['address_bits'] ?? 32}';
    _coreMhz.text = '${((clocks['core'] as Map?)?['mhz']) ?? ''}';
    _memMhz.text = '${((clocks['mem'] as Map?)?['mhz']) ?? ''}';
    _entry.text = _hex((doc['boot'] as Map?)?['entry']);
    // Ausente vale ligado, como no Tools.
    _strict = doc['strict_periph'] != false;
    _dirty = false;
    _pendingCore = null;
    _draft = null;
    _bootText = null;
  }

  static String _hex(dynamic v) => v is int
      ? '0x${v.toRadixString(16).toUpperCase().padLeft(8, '0')}'
      : '${v ?? ''}';

  // ---- escrita no texto -------------------------------------------------

  void _edit(void Function() change) {
    try {
      change();
      setState(() => _dirty = true);
    } on StateError catch (e) {
      setState(() => _log = e.message);
    }
  }

  static final RegExp _val = RegExp(r'^[A-Za-z0-9_+.x-]+$');

  String? _check(String label, String v) {
    if (v.isEmpty || !_val.hasMatch(v)) {
      setState(() => _log = 'Valor inválido em $label: "$v".');
      return null;
    }
    return v;
  }

  /// Grava o `platform.yaml`; devolve falso se o arquivo não pôde ser escrito.
  Future<bool> _save() async {
    try {
      await File(_project.platformFile).writeAsString(_yaml.text);
    } on FileSystemException catch (e) {
      setState(
        () => _log = 'Não foi possível salvar: ${e.message} (${e.path})',
      );
      return false;
    }
    setState(() {
      _dirty = false;
      _log = 'Salvo em ${_project.platformFile}';
    });
    return true;
  }

  /// Pergunta antes de sair com alterações não salvas.
  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Descartar alterações?'),
        content: const Text(
          'O platform.yaml tem alterações que não foram salvas.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Continuar editando'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Descartar'),
          ),
        ],
      ),
    );
    if (discard != true || !mounted) return;
    setState(() => _dirty = false);
    // O PopScope só libera a saída no quadro seguinte.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  // ---- Tools ------------------------------------------------------------

  Future<void> _generate({required bool check}) async {
    if (_dirty && !await _save()) return;
    setState(() {
      _busy = true;
      _log = check ? 'Conferindo…' : 'Gerando…';
    });
    final out = p.join(_project.repo, 'build', _project.name);
    final r = await widget.runner.run(
      [
        'board',
        'generate',
        '--platform',
        _project.platformFile,
        '--out',
        out,
        '--boards-dir',
        p.join(_project.repo, 'boards'),
        if (check) '--check',
      ],
      cwd: _project.repo,
      mounts: [_project.folder],
    );
    if (!mounted) return;
    RunResult? software;
    if (r.ok && !check && hasSoftware(_project)) {
      software = await widget.runner.refreshSoftware(_project);
      if (!mounted) return;
    }
    setState(() {
      _busy = false;
      _log =
          '${r.ok ? (check ? 'OK: nada difere do que seria gerado.\n' : 'Hardware gerado.\n') : 'FALHOU (código ${r.code})\n'}'
          '${r.out}${r.err}'
          '${software == null
              ? ''
              : software.ok
              ? '\nDrivers da aplicação atualizados.'
              : '\nO hardware foi gerado, mas os drivers não foram atualizados:\n${software.out}${software.err}'}';
    });
  }

  /// Roda um subcomando do Tools sobre a plataforma do projeto, no
  /// container, e mostra a saída. [global] vai antes do subcomando.
  Future<void> _runTool(
    String label,
    List<String> args, {
    List<String> global = const [],
  }) async {
    if (_dirty && !await _save()) return;
    setState(() {
      _busy = true;
      _log = '$label…';
    });
    final r = await widget.runner.run(
      ['--root', _project.repo, ...global, ...args],
      cwd: _project.repo,
      mounts: [_project.folder],
    );
    setState(() {
      _busy = false;
      _log =
          '${r.ok ? 'OK' : 'FALHOU (código ${r.code})'}: $label\n${r.out}${r.err}';
    });
  }

  String get _platformRel =>
      p.relative(_project.platformFile, from: _project.repo);
  String get _configFile =>
      p.join(p.dirname(_project.platformFile), 'config.yaml');

  /// O `config.yaml` da plataforma diz de onde vêm os testes (`paths.c_dir`
  /// ou `paths.asm_dir`). Sem isso, compilar e simular não têm o que rodar.
  bool get _hasTests {
    final f = File(_configFile);
    if (!f.existsSync()) return false;
    final paths = _yamlOf(f.readAsStringSync())['paths'];
    return paths is Map && (paths['c_dir'] != null || paths['asm_dir'] != null);
  }

  static Map<String, dynamic> _yamlOf(String text) => YamlText(text).parse();

  Widget _simTab() {
    final tests = _hasTests;
    final config = p.relative(_configFile, from: _project.repo);
    final global = ['--config', config];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Simulação no dev_tools: GHDL e cocotb simulam o núcleo, '
          'o Spike roda os mesmos programas como referência.',
        ),
        const SizedBox(height: 12),
        Text('Mapa de memória', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          children: [
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () => _runTool('Conferir o mapa', [
                      'generate-memory-map',
                      '--platform',
                      _platformRel,
                      '--check',
                    ]),
              child: const Text('Conferir mapa'),
            ),
            FilledButton.tonal(
              onPressed: _busy
                  ? null
                  : () => _runTool('Gerar o mapa', [
                      'generate-memory-map',
                      '--platform',
                      _platformRel,
                    ]),
              child: const Text('Gerar mapa'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          'Programas de teste',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (!tests)
          Text(
            'Este projeto não aponta para programas de teste: o config.yaml '
            '(${p.basename(_configFile)}) não tem paths.c_dir nem paths.asm_dir. '
            'Sem eles, compilar e simular não têm o que rodar.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: _busy || !tests
                  ? null
                  : () => _runTool('Compilar', [
                      'compile',
                      '--emit',
                      'hex',
                    ], global: global),
              child: const Text('Compilar'),
            ),
            FilledButton(
              onPressed: _busy || !tests
                  ? null
                  : () => _runTool('Simular (GHDL/cocotb)', [
                      'sim',
                    ], global: global),
              child: const Text('Simular (GHDL/cocotb)'),
            ),
            FilledButton.tonal(
              onPressed: _busy || !tests
                  ? null
                  : () => _runTool('Spike', ['spike-run'], global: global),
              child: const Text('Rodar no Spike'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_busy) const LinearProgressIndicator(),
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
    );
  }

  // ---- telas ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final error = _loadError;
    if (error != null) {
      return Scaffold(
        appBar: AppBar(title: Text(_project.name)),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Não foi possível ler ${_project.platformFile}.'),
            const SizedBox(height: 8),
            SelectableText(error),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: () => setState(_reload),
                child: const Text('Ler de novo'),
              ),
            ),
          ],
        ),
      );
    }
    final doc = _yaml.parse();
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) await _confirmDiscard();
      },
      child: DefaultTabController(
        length: 9,
        child: Scaffold(
          appBar: AppBar(
            title: Text('${_project.name}${_dirty ? ' •' : ''}'),
            actions: [
              TextButton.icon(
                onPressed: _dirty ? _save : null,
                icon: const Icon(Icons.save),
                label: const Text('Salvar'),
              ),
            ],
            bottom: const TabBar(
              isScrollable: true,
              tabs: [
                Tab(text: 'Placa'),
                Tab(text: 'Núcleo'),
                Tab(text: 'Memória'),
                Tab(text: 'Periféricos'),
                Tab(text: 'Diagrama'),
                Tab(text: 'Relógios'),
                Tab(text: 'Simulação'),
                Tab(text: 'Software'),
                Tab(text: 'Gerar'),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              _boardTab(),
              _coreTab(),
              _memoryTab(doc),
              _peripheralsTab(doc),
              _diagramTab(doc),
              _clocksTab(),
              _simTab(),
              _softwareTab(),
              _generateTab(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _boardTab() {
    final b = _board;
    if (b == null) {
      return const Center(child: Text('board.yaml da placa não encontrado.'));
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(b.name, style: Theme.of(context).textTheme.titleLarge),
        Text('${b.family} · ${b.device}'),
        const SizedBox(height: 12),
        const Text('Entrada e saída (só leitura; vem do board.yaml)'),
        for (final e in b.io.entries)
          ListTile(
            dense: true,
            title: Text(e.key),
            subtitle: Text('${e.value} · ${signalCount(e.value)}'),
          ),
        const SizedBox(height: 12),
        for (final n in b.notes) Text('• $n'),
        const SizedBox(height: 12),
        ExpansionTile(
          title: Text('Pinos (${b.pins.length}, só leitura)'),
          children: [
            for (final s in b.pins)
              ListTile(
                dense: true,
                title: Text(s.name),
                trailing: Text('${s.pin} · ${s.confirmed}'),
              ),
          ],
        ),
      ],
    );
  }

  // ---- núcleo -----------------------------------------------------------

  /// O núcleo do arquivo (ou o escolhido e ainda não aceito) como perfil e
  /// extras; null enquanto a matriz de perfis do Tools não chegou.
  ({String profile, Set<String> extras})? _core() {
    final matrix = widget.matrix;
    if (matrix == null) return null;
    if (_pendingCore != null) return _pendingCore;
    final core = _yaml.parse()['core'];
    return core is Map
        ? coreToPicker({
            for (final e in core.entries) '${e.key}': e.value,
          }, matrix)
        : null;
  }

  bool get _accessFaults => (_core()?.extras ?? const <String>{}).any(
    (e) => e.toLowerCase() == 'accessfaults',
  );

  /// XLEN da base: 64 em RV64, 32 em RV32.
  int get _xlen => (_core()?.profile ?? '').startsWith('rv64') ? 64 : 32;

  void _setCore(String profile, Set<String> extras) {
    final matrix = widget.matrix!;
    setState(() => _pendingCore = (profile: profile, extras: extras));
    final core = matrix.supported(profile)
        ? coreFromPicker(profile, extras, matrix)
        : null;
    if (core == null) {
      _toast(
        'O Tools ainda não aceita este núcleo (RV64): o arquivo não foi alterado.',
      );
      return;
    }
    setState(() => _pendingCore = null);
    _edit(() => _yaml.replaceBlock('core', emitLines(core, 2)));
  }

  Widget _coreTab() {
    final theme = Theme.of(context);
    final core = _core();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Núcleo', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (widget.matrix == null || core == null)
          const Text('A lista de perfis válidos do Tools ainda não carregou.')
        else
          CorePicker(
            matrix: widget.matrix!,
            profile: core.profile,
            extras: core.extras,
            onChanged: _setCore,
          ),
        const SizedBox(height: 24),
        Text('Memórias e caches', style: theme.textTheme.titleMedium),
        const Text(
          'A memória interna ou externa, os vários segmentos e a cache de cada um ficam na aba Memória.',
        ),
        const SizedBox(height: 24),
        Text('Periféricos', style: theme.textTheme.titleMedium),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text(
            'Acesso ao que sobra da janela de um periférico é falha',
          ),
          subtitle: const Text('strict_periph'),
          value: _strict,
          onChanged: (v) {
            _edit(() => _yaml.setOrAppendTop('strict_periph', '$v'));
            _strict = v;
          },
        ),
        const Text('Os periféricos ficam na aba Periféricos.'),
      ],
    );
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          width: 520,
          content: Text(message),
        ),
      );
  }

  // ---- memória ----------------------------------------------------------

  /// Cópia do bloco `memory` do arquivo, que se pode alterar à vontade.
  Map<String, dynamic> _memoryMap() {
    final m = _yaml.parse()['memory'];
    return m is Map
        ? (jsonDecode(jsonEncode(m)) as Map<String, dynamic>)
        : <String, dynamic>{};
  }

  /// O rascunho da memória da aba: parte do arquivo e só vai para ele em Aplicar.
  MemoryDraft? _draft;

  /// O tamanho da memória de inicialização como foi digitado (nulo até a aba abrir).
  String? _bootText;

  /// O rascunho mudou em relação ao que está no arquivo.
  bool get _draftChanged =>
      _draft != null &&
      jsonEncode(_draft!.toMemory()) !=
          jsonEncode(MemoryDraft.fromMemory(_memoryMap()).toMemory());

  /// Grava o rascunho da memória no arquivo, levando junto o ponto de
  /// entrada e os bancos da FLASH se o primeiro segmento de instruções andou.
  void _applyDraft(Map<String, dynamic> doc) {
    final plan = planMemory(doc, memory: _draft!.toMemory());
    if (plan.error != null) {
      _toast(plan.error!);
      return;
    }
    _edit(() {
      applyPlan(_yaml, doc, plan);
      if (plan.entry != null) _entry.text = _hex(plan.entry);
    });
    setState(() {
      _draft = MemoryDraft.fromMemory(_memoryMap());
      _bootText = null;
    });
  }

  /// Largura do endereço (`address_bits`) e tamanho da memória de inicialização.
  List<Widget> _addressAndBoot(Map<String, dynamic> doc) {
    final xlen = _xlen;
    final needed = requiredAddressBits(doc);
    final draft = _draft ?? MemoryDraft.fromMemory(_memoryMap());
    return [
      Text(
        'Barramento de endereços (addr_t)',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _addr,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: 'Largura do endereço, em bits',
          helperText:
              '16 bits até o XLEN da base ($xlen). Este mapa pede pelo menos $needed bits. Enter confirma.',
        ),
        onSubmitted: (v) {
          final bits = int.tryParse(v.trim());
          final problem = MemoryModel.checkAddressBits(
            bits,
            needed: needed,
            xlen: xlen,
          );
          if (problem != null) {
            _toast(problem);
            return;
          }
          // Com menos bits que o XLEN o Tools exige AccessFaults (V-A5): liga sozinho.
          final matrix = widget.matrix;
          final core = _core();
          if (bits! < xlen &&
              !_accessFaults &&
              matrix != null &&
              core != null) {
            final fixed = enableExtra(
              matrix,
              core.profile,
              core.extras,
              'AccessFaults',
            );
            if (fixed == null) {
              _toast(
                'Com $bits bits o núcleo precisa de AccessFaults, e as extensões atuais não permitem.',
              );
              return;
            }
            _setCore(fixed.profile, fixed.extras);
            _toast(
              'Liguei a extensão AccessFaults: ela é exigida com menos de $xlen bits de endereço.',
            );
          }
          _edit(() => _yaml.setOrAppendTop('address_bits', '$bits'));
        },
      ),
      const SizedBox(height: 20),
      Text(
        'Memória de Inicialização (BOOT_MEMORY)',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      SizedBox(
        width: 300,
        child: SyncField(
          label: 'Tamanho (potência de 2: 512, 4K, 8K…)',
          value: _bootText ??= sizeText(draft.bootBytes),
          helper: 'A primeira memória de instruções e o ponto de entrada acompanham. Vale em Aplicar.',
          error: (_bootText ?? '').trim().isEmpty
              ? null
              : bootSizeProblem(_bootText!),
          onChanged: (v) => setState(() {
            _bootText = v;
            // Só um tamanho válido muda o rascunho; o inválido fica na tela com o erro.
            if (bootSizeProblem(v) == null) {
              (_draft ??= MemoryDraft.fromMemory(
                _memoryMap(),
              )).setBootBytes(evalBytes(v.trim())!);
            }
          }),
        ),
      ),
      const SizedBox(height: 24),
    ];
  }

  Widget _memoryTab(Map<String, dynamic> doc) {
    final draft = _draft ??= MemoryDraft.fromMemory(_memoryMap());
    final plan = planMemory(doc, memory: draft.toMemory());
    final reserved = ((doc['reserved'] as Map?) ?? {}).cast<String, dynamic>();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ..._addressAndBoot(doc),
        Text('Memórias', style: Theme.of(context).textTheme.titleMedium),
        _AddressBar(segments: segmentsOf(draft.toMemory())),
        MemoryLayoutEditor(
          draft: draft,
          board: _board,
          onChanged: () => setState(() {}),
        ),
        if (plan.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              plan.error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        Row(
          children: [
            const Spacer(),
            OutlinedButton(
              onPressed: _draftChanged
                  ? () => setState(() {
                      _draft = MemoryDraft.fromMemory(_memoryMap());
                      _bootText = null;
                    })
                  : null,
              child: const Text('Descartar'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed:
                  _draftChanged &&
                      plan.error == null &&
                      (_bootText == null || bootSizeProblem(_bootText!) == null)
                  ? () => _applyDraft(doc)
                  : null,
              child: const Text('Aplicar memórias'),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          'Palavras reservadas',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        TableEditor(
          key: ValueKey('reserved-${_yaml.text.hashCode}'),
          columns: const [
            Col('name', 'Nome'),
            Col('base', 'Base (hex)'),
            Col('size', 'Tamanho'),
          ],
          rows: [
            for (final e in reserved.entries)
              {
                'name': e.key,
                'base': _hex((e.value as Map)['base']),
                'size': '${(e.value as Map)['size']}',
              },
          ],
          onApply: (rows) {
            final next = <String, dynamic>{};
            for (final r in rows) {
              final base = parseAddress(r['base']!);
              if (_check('name', r['name']!) == null ||
                  base == null ||
                  _check('size', r['size']!) == null) {
                return;
              }
              next[r['name']!] = {'base': base, 'size': r['size']};
            }
            _edit(() => _yaml.replaceBlock('reserved', emitLines(next, 2)));
          },
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _entry,
          decoration: const InputDecoration(
            labelText: 'Endereço de entrada do boot (hex)',
          ),
          onSubmitted: (v) {
            final ok = _check('boot.entry', v.trim());
            if (ok != null) _edit(() => _yaml.setNestedScalar('entry', ok));
          },
        ),
      ],
    );
  }

  // ---- periféricos ------------------------------------------------------

  Widget _peripheralsTab(Map<String, dynamic> doc) {
    final instances = instancesOf(doc);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Cada periférico é uma instância com nome, tipo e endereço livre, alinhado à janela dele. '
          'Pode haver quantas quiser de cada tipo. Papel e agrupamento valem para gpio e seg_display '
          '(all, solo, pairs ou trios).',
        ),
        const SizedBox(height: 8),
        TableEditor(
          key: ValueKey('periph-${_yaml.text.hashCode}'),
          columns: const [
            Col('name', 'Nome'),
            Col('kind', 'Tipo'),
            Col('role', 'Papel'),
            Col('groups', 'Agrupamento'),
            Col('extra', 'Opções'),
            Col('base', 'Base (hex)'),
            Col('size', 'Tamanho'),
          ],
          rows: [
            for (final i in instances)
              {
                'name': i.name,
                'kind': i.kind,
                'role': i.role ?? '',
                'groups': groupsText(i.groups),
                'extra': extraText(i.extra),
                'base': i.address == null ? '' : hex(i.address!),
                'size': i.size,
              },
          ],
          onApply: (rows) {
            final next = <PeripheralInstance>[];
            for (final r in rows) {
              final kind = r['kind']!.trim();
              if (kindOf(kind) == null ||
                  evalBytes(r['size']!.trim()) == null) {
                _toast('Tipo ou tamanho inválido em "${r['name']}".');
                return;
              }
              final role = r['role']!.trim();
              final groupsTextValue = r['groups']!.trim();
              final groups = groupsTextValue.isEmpty
                  ? null
                  : parseGroupsText(groupsTextValue);
              if (groupsTextValue.isNotEmpty && groups == null) {
                _toast(
                  'Agrupamento inválido em "${r['name']}": use all, solo ou uma lista como [[0,1],[2,3]].',
                );
                return;
              }
              final board = _board;
              final groupRole = kind == 'seg_display'
                  ? 'display'
                  : (role.isEmpty ? null : role);
              if (groups != null && board != null && groupRole != null) {
                final problem = groupsProblem(
                  groups,
                  roleCount(groupRole, board),
                );
                if (problem != null) {
                  _toast('${r['name']}: $problem');
                  return;
                }
              }
              next.add(
                PeripheralInstance(
                  name: r['name']!.trim(),
                  kind: kind,
                  address: parseAddress(r['base']!),
                  size: r['size']!.trim(),
                  role: role.isEmpty ? null : role,
                  groups: groups,
                  extra: parseExtraText(r['extra'] ?? ''),
                  // Sem coluna na tabela: seguem os da instância de mesmo nome.
                  tx: instances
                      .where((i) => i.name == r['name']!.trim())
                      .firstOrNull
                      ?.tx,
                  rx: instances
                      .where((i) => i.name == r['name']!.trim())
                      .firstOrNull
                      ?.rx,
                ),
              );
            }
            final bits = doc['address_bits'] is int
                ? doc['address_bits'] as int
                : 32;
            final board = _board;
            final problems = {
              ...checkPeripherals(next, bits, segmentsOf(_memoryMap())),
              if (board != null) ...pinConflicts(next, board),
              if (board != null) ...busProblems(next, board),
            };
            if (problems.isNotEmpty) {
              _toast('${problems.keys.first}: ${problems.values.first}');
              return;
            }
            _edit(
              () => applyPeripherals(
                _yaml,
                doc,
                next,
                board ?? BoardInfo('', '', '', const {}, const [], const []),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _diagramTab(Map<String, dynamic> doc) {
    final core = (doc['core'] is Map)
        ? Map<String, dynamic>.from(doc['core'] as Map)
        : <String, dynamic>{};
    final exts = [
      for (final e in (core['extensions'] as List? ?? const [])) '$e',
    ];
    final memory = MemoryDraft.fromMemory(_memoryMap());
    final boot = _memoryMap()['boot'];
    final bits = doc['address_bits'] is int ? doc['address_bits'] as int : 32;
    final cpu = buildCpuDiagram(exts, baseE: core['base'] == 'E');
    final top = buildTopDiagram(
      memory,
      instancesOf(doc),
      addressBits: bits,
      bootBytes: boot is Map ? evalBytes(boot['size']) : null,
    );
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Top level', style: theme.textTheme.titleMedium),
        const Text(
          'CPU, barramento e memórias do mapa salvo. Arraste e use a roda para dar zoom.',
        ),
        const SizedBox(height: 8),
        DiagramView(diagram: top, height: 420),
        const SizedBox(height: 24),
        Text('CPU interna', style: theme.textTheme.titleMedium),
        const Text(
          'Pipeline, barramentos de controle, stall e redirecionamento. As caixas e faixas coloridas são o que cada extensão ligada adiciona; a etiqueta +X marca o que ela só muda.',
        ),
        const SizedBox(height: 8),
        DiagramView(diagram: cpu, height: 640),
        const SizedBox(height: 16),
        DiagramLegend(active: cpu.active),
      ],
    );
  }

  Widget _clocksTab() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _clockField(_coreMhz, 'Relógio do núcleo (MHz)', 'core'),
      _clockField(_memMhz, 'Relógio da memória (MHz)', 'mem'),
      const Text('Enter confirma. A fase e o PLL saem do Tools ao gerar.'),
    ],
  );

  Widget _clockField(TextEditingController c, String label, String key) =>
      TextField(
        controller: c,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(labelText: label),
        onSubmitted: (v) {
          final n = int.tryParse(v.trim());
          if (n == null || n <= 0) {
            setState(() => _log = 'MHz inválido: "$v".');
            return;
          }
          _edit(() => _yaml.setFlowField(key, 'mhz', '$n'));
        },
      );

  Future<void> _createApplication() async {
    if (_pendingCore != null) {
      setState(
        () => _log = 'Escolha um núcleo suportado antes de criar o software.',
      );
      return;
    }
    if (_dirty && !await _save()) return;
    setState(() {
      _busy = true;
      _log = 'Criando projeto ${_softwareLanguage.label} e drivers…';
    });
    final result = await createSoftware(
      _project,
      _softwareLanguage,
      widget.runner,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _log = result.ok
          ? 'Projeto ${_softwareLanguage.label} criado em ${_project.folder}. Abra-o no VS Code e reabra no Dev Container.'
          : 'O software não foi criado. Seus arquivos foram preservados.\n${result.out}${result.err}';
    });
  }

  Future<void> _refreshApplication() async {
    if (_dirty && !await _save()) return;
    setState(() {
      _busy = true;
      _log = 'Atualizando drivers da plataforma…';
    });
    final result = await widget.runner.refreshSoftware(_project);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _log = result.ok
          ? 'Drivers C/Rust atualizados a partir da plataforma.'
          : 'Os drivers não foram atualizados.\n${result.out}${result.err}';
    });
  }

  Future<void> _openVSCode() async {
    try {
      final result = await Process.run('code', [_project.folder]);
      if (!mounted) return;
      setState(
        () => _log = result.exitCode == 0
            ? 'Projeto aberto no VS Code.'
            : 'Abra a pasta no VS Code: ${_project.folder}\n${result.stderr}',
      );
    } on ProcessException {
      if (mounted) {
        setState(() => _log = 'Abra esta pasta no VS Code: ${_project.folder}');
      }
    }
  }

  Widget _softwareTab() {
    final existing = hasSoftware(_project);
    final core = _yaml.parse()['core'] as Map?;
    final profile = 'rv${core?['type']}${core?['base']}'.toLowerCase();
    final problem = softwareProfileProblem(_softwareLanguage, profile);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          existing ? 'Aplicação C/Rust' : 'Adicionar aplicação C/Rust',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        const Text(
          'O código, os drivers e as configurações do VS Code usam o mapa e o núcleo deste projeto. O Dev Container usa o SDK incluído na própria pasta.',
        ),
        const SizedBox(height: 16),
        if (!existing) ...[
          SoftwareLanguagePicker(
            value: _softwareLanguage,
            allowHardware: false,
            onChanged: _busy
                ? null
                : (value) => setState(() => _softwareLanguage = value),
          ),
          const SizedBox(height: 12),
          if (problem != null)
            Text(
              problem,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: _busy || problem != null ? null : _createApplication,
              child: const Text('Criar aplicação e drivers'),
            ),
          ),
        ] else ...[
          SelectableText(_project.folder),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: _busy ? null : _openVSCode,
                child: const Text('Abrir no VS Code'),
              ),
              OutlinedButton(
                onPressed: _busy ? null : _refreshApplication,
                child: const Text('Atualizar drivers'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Ao gerar o hardware novamente, os drivers também são atualizados. Arquivos gerados que você editou não são sobrescritos.',
          ),
        ],
        if (_log.isNotEmpty) ...[
          const SizedBox(height: 16),
          SelectableText(_log),
        ],
      ],
    );
  }

  Widget _generateTab() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Wrap(
        spacing: 12,
        children: [
          FilledButton(
            onPressed: _busy ? null : () => _generate(check: true),
            child: const Text('Conferir'),
          ),
          FilledButton.tonal(
            onPressed: _busy ? null : () => _generate(check: false),
            child: const Text('Gerar'),
          ),
        ],
      ),
      const SizedBox(height: 12),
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
      const SizedBox(height: 12),
      ExpansionTile(
        title: const Text('platform.yaml (texto)'),
        children: [
          SelectableText(
            _yaml.text,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ],
      ),
    ],
  );
}

/// Faixa que mostra as memórias no espaço de endereços, em escala de log do
/// tamanho para que uma memória de 4K apareça ao lado de uma de 64M.
class _AddressBar extends StatelessWidget {
  const _AddressBar({required this.segments});

  final List<({String name, int base, int bytes})> segments;

  @override
  Widget build(BuildContext context) {
    if (segments.isEmpty) return const SizedBox.shrink();
    final sorted = [...segments]..sort((a, b) => a.base.compareTo(b.base));
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          for (final s in sorted)
            Expanded(
              flex: 1 + (_log2(s.bytes) * 2).round(),
              child: Tooltip(
                message:
                    '${s.name}  0x${s.base.toRadixString(16).toUpperCase()}  ${sizeText(s.bytes)}',
                child: Container(
                  height: 36,
                  margin: const EdgeInsets.only(right: 2),
                  alignment: Alignment.center,
                  color: s.name.contains('Dados')
                      ? scheme.tertiaryContainer
                      : scheme.primaryContainer,
                  child: Text(s.name, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
        ],
      ),
    );
  }

  static double _log2(num v) => v <= 1 ? 0 : log(v) / ln2;
}
