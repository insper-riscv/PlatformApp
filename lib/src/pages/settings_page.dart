import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../tools/runner.dart';
import '../widgets/panels.dart';

/// Configurações: a cópia local da base e a imagem `dev_tools`, com
/// verificação e atualização.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.state});

  final AppState state;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  AppState get _s => widget.state;
  late final _source = TextEditingController(text: _s.settings.baseSource);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _s.checkUpdates());
  }

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Configurações'),
        actions: [
          TextButton.icon(
            onPressed: _s.checking ? null : _s.checkUpdates,
            icon: const Icon(Icons.sync),
            label: const Text('Verificar atualizações'),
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
                if (_s.checking) const LinearProgressIndicator(),
                _baseCard(context),
                _imageCard(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Linha "rótulo: valor" com o valor selecionável.
  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 190, child: Text(label)),
        Expanded(child: SelectableText(value)),
      ],
    ),
  );

  Widget _baseCard(BuildContext context) {
    final base = _s.base;
    return _card(context, 'Base (Platform e módulos)', [
      _row(
        'Situação',
        base == null
            ? 'não consultada'
            : !base.present
            ? 'não baixada'
            : switch (base.updateAvailable) {
                true => 'atualização disponível',
                false => 'atualizada',
                null => 'não foi possível consultar o remoto',
              },
      ),
      _row('Origem', _s.baseDescription),
      _row('Pasta', _s.api.baseFolder),
      if (base?.platformCommit != null)
        _row('Commit da Platform', base!.platformCommit!),
      if (base?.remoteCommit != null)
        _row('Commit no remoto', base!.remoteCommit!),
      for (final m
          in base?.modules.entries ?? const <MapEntry<String, dynamic>>[])
        _row(m.key, '${m.value}'),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey('base-source'),
        controller: _source,
        decoration: const InputDecoration(
          labelText: 'Origem para baixar de novo',
          helperText: 'Vazio usa insper-riscv/Platform. Vale quando não há cópia na pasta acima.',
        ),
        onChanged: _s.setBaseSource,
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton.icon(
          onPressed: _s.busy ? null : _s.updateBase,
          icon: const Icon(Icons.download),
          label: Text(
            base?.present ?? false ? 'Atualizar a base' : 'Baixar a base',
          ),
        ),
      ),
      OperationPanel(
        running: _s.busy,
        lines: _s.log,
        status: _s.message,
        onCancel: _s.cancel,
      ),
    ]);
  }

  Widget _imageCard(BuildContext context) {
    final present = _s.imageLocal != null;
    return _card(context, 'Tools (imagem Docker dev_tools)', [
      _row(
        'Situação',
        !present
            ? 'não baixada'
            : _s.imageRemote == null
            ? 'não foi possível consultar o GitHub'
            : _s.imageOutdated
            ? 'atualização disponível'
            : 'atualizada',
      ),
      _row('Imagem', toolsImage),
      _row('Digest em uso', _s.imageLocal ?? 'não baixada'),
      _row('Digest no GitHub (GHCR)', _s.imageRemote ?? 'desconhecido'),
      if (_s.imageCreated != null) _row('Criada em', _s.imageCreated!),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton.icon(
          onPressed: _s.imageBusy ? null : _s.updateImage,
          icon: const Icon(Icons.download),
          label: Text(present ? 'Atualizar imagem' : 'Baixar imagem'),
        ),
      ),
      if (_s.imageMessage.isNotEmpty) SelectableText(_s.imageMessage),
      if (_s.imageBusy) ...[
        LinearProgressIndicator(value: _s.imageProgress),
        if (_s.imageProgressText.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_s.imageProgressText),
          ),
      ],
    ]);
  }

  Widget _card(BuildContext context, String title, List<Widget> children) =>
      Card(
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
}
