/// Os ajustes do projeto que não têm aba própria, em cartões com nomes em
/// português. O que vale ou não vale continua sendo o Tools que diz.
library;

import 'package:material_ui/material_ui.dart';

import '../tools/changes.dart';
import 'columns.dart';

/// As chaves que os cartões mostram.
const settingsKeys = {
  'platform',
  'board',
  'boards',
  'clocks',
  'console',
  'strict_periph',
  'interrupts',
  'io',
  'top',
  'profiles',
  'generate',
  'config',
};

const _clockNames = {
  'core': 'Núcleo',
  'fetch': 'Busca de instruções',
  'mem': 'Memória',
  'video': 'Vídeo',
};

const _clockFields = {
  'mhz': 'Frequência (MHz)',
  'phase_ps': 'Fase (ps)',
  'pin_phase_ps': 'Fase no pino (ps)',
};

const _videoFields = {
  'width': 'Largura da tela',
  'height': 'Altura da tela',
  'refresh_hz': 'Atualização (Hz)',
  'fb_width': 'Largura da imagem',
  'fb_height': 'Altura da imagem',
  'pixel_format': 'Formato do pixel',
};

const _fileNames = {
  'specs': 'Ligação do programa',
  'bank_specs': 'Ligação do banco',
  'banks_h': 'Cabeçalho dos bancos',
  'boot_ld': 'Ligação da BOOT',
  'boot_config_h': 'Configuração da BOOT',
  'runtime': 'Mapa em C',
  'vhdl': 'Mapa em VHDL',
  'config_pkg': 'Configuração em VHDL',
};

class ProjectSettings extends StatelessWidget {
  const ProjectSettings({
    super.key,
    required this.pending,
    required this.revision,
    required this.onChanged,
    this.consoleElsewhere = false,
  });

  final PendingDocument pending;

  /// Muda quando o documento é alterado fora daqui, para os campos nascerem de
  /// novo.
  final int revision;
  final VoidCallback onChanged;

  /// O console é escolhido na aba Periféricos.
  final bool consoleElsewhere;

  Map<dynamic, dynamic> _map(List<Object> path) {
    final value = valueAt(pending.current, path);
    return value is Map ? value : const {};
  }

  void _set(List<Object> path, Object? value) {
    pending.set(path, value);
    onChanged();
  }

  Widget _field(List<Object> path, String label, {String? helper}) =>
      TextFormField(
        key: ValueKey('setting:${path.join('.')}@$revision'),
        initialValue: fieldText(valueAt(pending.current, path)),
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 3,
          isDense: true,
        ),
        onChanged: (text) {
          // Um campo apagado não vira valor vazio no arquivo.
          if (text.trim().isEmpty) return;
          _set(path, parseFieldValue(text, pending.savedAt(path)));
        },
      );

  Widget _row(List<Widget> children) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (i, child) in children.indexed) ...[
        if (i > 0) const SizedBox(width: 12),
        Expanded(child: child),
      ],
    ],
  );

  Widget _card(
    BuildContext context,
    String id,
    String title,
    IconData icon,
    List<Widget> children,
  ) => Card(
    key: ValueKey('settings-$id'),
    margin: const EdgeInsets.only(bottom: 16),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 8),
              Text(title, style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
          for (final child in children) ...[const SizedBox(height: 12), child],
        ],
      ),
    ),
  );

  Widget _project(BuildContext context) {
    final boards = [
      if (pending.current['boards'] case final List<dynamic> list)
        for (final b in list) '$b',
    ];
    final board = pending.current['board'];
    return _card(context, 'project', 'Projeto', Icons.folder_outlined, [
      if (pending.current.containsKey('platform'))
        _field(['platform'], 'Nome da plataforma'),
      if (board != null)
        DropdownButtonFormField<String>(
          key: ValueKey('setting:board@$revision'),
          initialValue: '$board',
          decoration: const InputDecoration(
            labelText: 'Placa usada ao gerar',
            isDense: true,
          ),
          items: [
            for (final name in {'auto', ...boards, '$board'})
              DropdownMenuItem(
                value: name,
                child: Text(name == 'auto' ? 'Automática' : name),
              ),
          ],
          onChanged: (v) => _set(['board'], v),
        ),
      if (boards.isNotEmpty)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Placas do projeto:'),
            for (final b in boards) Chip(label: Text(b)),
          ],
        ),
    ]);
  }

  Widget _clocks(BuildContext context) {
    final clocks = _map(['clocks']);
    return _card(context, 'clocks', 'Relógios', Icons.schedule, [
      for (final entry in clocks.entries)
        if (entry.value case final Map<dynamic, dynamic> clock) ...[
          Text(_clockNames[entry.key] ?? '${entry.key}'),
          _row([
            for (final key in clock.keys)
              _field([
                'clocks',
                '${entry.key}',
                '$key',
              ], _clockFields[key] ?? '$key'),
          ]),
        ],
    ]);
  }

  Widget _behaviour(BuildContext context) {
    final console = pending.current['console'];
    final strict = pending.current['strict_periph'];
    return _card(context, 'behaviour', 'Comportamento', Icons.tune, [
      if (console != null && consoleElsewhere)
        const Text('O console é escolhido na aba Periféricos.')
      else if (console != null)
        DropdownButtonFormField<String>(
          key: ValueKey('setting:console@$revision'),
          initialValue: '$console',
          decoration: const InputDecoration(
            labelText: 'Console (entrada e saída de texto)',
            isDense: true,
          ),
          items: [
            for (final name in {'jtag', 'pinos', '$console'})
              DropdownMenuItem(
                value: name,
                child: Text(switch (name) {
                  'jtag' => 'JTAG (sem pinos)',
                  'pinos' => 'UART nos pinos da placa',
                  _ => name,
                }),
              ),
          ],
          onChanged: (v) => _set(['console'], v),
        ),
      if (strict is bool)
        SwitchListTile(
          key: const ValueKey('setting:strict_periph'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Acesso estrito aos periféricos'),
          subtitle: const Text(
            'Acessar a sobra da janela de um periférico, além dos registradores '
            'dele, termina em erro.',
          ),
          value: strict,
          onChanged: (v) => _set(['strict_periph'], v),
        ),
    ]);
  }

  Widget _interrupts(BuildContext context) {
    final section = _map(['interrupts']);
    final plic = section['plic'];
    final sources = section['sources'];
    return _card(context, 'interrupts', 'Interrupções', Icons.bolt, [
      _row([
        for (final key in const ['clock_hz', 'mtime_hz'])
          if (section.containsKey(key))
            _field([
              'interrupts',
              key,
            ], key == 'mtime_hz' ? 'Contagem do timer (Hz)' : 'Relógio (Hz)'),
        if (plic is Map && plic.containsKey('priority_bits'))
          _field([
            'interrupts',
            'plic',
            'priority_bits',
          ], 'Bits de prioridade do PLIC'),
      ]),
      if (sources is List && sources.isNotEmpty) ...[
        const Text('Linhas ligadas ao PLIC'),
        for (final (i, source) in sources.indexed)
          if (source is Map)
            _row([
              _field(['interrupts', 'sources', i, 'name'], 'Origem'),
              _field(['interrupts', 'sources', i, 'id'], 'Número'),
            ]),
      ],
    ]);
  }

  Widget _video(BuildContext context) {
    final video = _map(['io', 'video']);
    final keys = [for (final key in video.keys) '$key'];
    return _card(context, 'video', 'Vídeo', Icons.tv, [
      for (var i = 0; i < keys.length; i += 2)
        _row([
          for (final key in keys.skip(i).take(2))
            _field(['io', 'video', key], _videoFields[key] ?? key),
          if (i + 1 == keys.length) const SizedBox(),
        ]),
    ]);
  }

  /// Os caminhos que o Tools usa: raramente mudam, por isso vêm fechados.
  Widget _files(BuildContext context) {
    final generate = _map(['generate']);
    return Card(
      key: const ValueKey('settings-files'),
      margin: const EdgeInsets.only(bottom: 16),
      child: ExpansionTile(
        leading: const Icon(Icons.description_outlined),
        title: const Text('Arquivos gerados'),
        subtitle: const Text('Onde o Tools lê e escreve. Raramente mudam.'),
        shape: const Border(),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          for (final child in [
            if (pending.current.containsKey('top'))
              _field(['top'], 'Entidade do topo'),
            if (pending.current.containsKey('profiles'))
              _field(['profiles'], 'Perfis do núcleo'),
            for (final entry in generate.entries)
              if (entry.value case final Map<dynamic, dynamic> file
                  when file.containsKey('path'))
                _field([
                  'generate',
                  '${entry.key}',
                  'path',
                ], _fileNames[entry.key] ?? '${entry.key}')
              else if (entry.value case final List<dynamic> files)
                for (final (i, file) in files.indexed)
                  if (file is Map && file.containsKey('path'))
                    _field([
                      'generate',
                      '${entry.key}',
                      i,
                      'path',
                    ], '${_fileNames[entry.key] ?? entry.key} ${i + 1}'),
          ]) ...[const SizedBox(height: 12), child],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = pending.current;
    bool has(List<String> keys) => keys.any(current.containsKey);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CardGrid(
          minWidth: 480,
          children: [
            if (has(['platform', 'board', 'boards'])) _project(context),
            if (_map(['clocks']).isNotEmpty) _clocks(context),
            if (has(['console', 'strict_periph'])) _behaviour(context),
            if (_map(['interrupts']).isNotEmpty) _interrupts(context),
            if (_map(['io', 'video']).isNotEmpty) _video(context),
          ],
        ),
        if (has(['top', 'profiles', 'generate'])) _files(context),
      ],
    );
  }
}
