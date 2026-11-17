import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../tools.dart';

/// Configurações: versões (cache da `main` e imagem `dev_tools`), com
/// verificação e atualização, e o comando do Tools.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.state});

  final AppState state;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {

  AppState get _s => widget.state;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _s.checkUpdates());
  }

  static String _short(String? hash, {int n = 12}) {
    if (hash == null) return 'desconhecido';
    final h = hash.startsWith('sha256:') ? hash.substring(7) : hash;
    return h.length > n ? h.substring(0, n) : h;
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
            child: ListView(padding: const EdgeInsets.all(20), children: [
              if (_s.checking) const LinearProgressIndicator(),
              _dataCard(context),
              _imageCard(context),
              if (_s.message.isNotEmpty)
                _output(_s.message),
              if (_s.imageMessage.isNotEmpty)
                _output(_s.imageMessage),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _output(String text) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: SelectableText(text, style: const TextStyle(fontFamily: 'monospace')),
        ),
      );

  /// Linha "rótulo: valor" com o valor selecionável.
  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 190, child: Text(label)),
          Expanded(child: SelectableText(value)),
        ]),
      );

  Widget _status(BuildContext context, {required bool known, required bool outdated, required bool present}) {
    final cs = Theme.of(context).colorScheme;
    final (IconData icon, Color color, String text) = !present
        ? (Icons.cloud_download, cs.primary, 'Não baixado')
        : !known
            ? (Icons.help_outline, cs.outline, 'Falha ao consultar o GitHub')
            : outdated
                ? (Icons.upgrade, cs.primary, 'Atualização disponível')
                : (Icons.check_circle, cs.tertiary, 'Atualizado');
    return Row(children: [
      Icon(icon, color: color, size: 18),
      const SizedBox(width: 6),
      Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
    ]);
  }

  Widget _dataCard(BuildContext context) {
    final present = _s.cache.downloaded;
    final known = _s.cacheRemote != null && _s.cacheLocal != null;
    final needs = !present || _s.cacheOutdated;
    return _card(context, 'Dados do Insper-RISC-V (main)', [
      _status(context, known: known, outdated: _s.cacheOutdated, present: present),
      const SizedBox(height: 8),
      _row('Pasta', _s.cache.root),
      if (present) ...[
        _row('Commit em uso', _s.cacheLocal ?? _s.version),
        _row('Commit da main no GitHub', _short(_s.cacheRemote, n: 40)),
        _row('Conteúdo', '${_s.catalog.boards.length} placas · ${_s.catalog.profiles.length} perfis · ${_s.version}'),
      ],
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerRight,
        child: _action(
          needs: needs,
          busy: _s.busy,
          label: present ? 'Atualizar dados' : 'Baixar dados',
          onPressed: _s.sync,
        ),
      ),
      if (_s.busy) const LinearProgressIndicator(),
    ]);
  }

  Widget _imageCard(BuildContext context) {
    final present = _s.imageLocal != null;
    final known = present && _s.imageRemote != null;
    final needs = !present || _s.imageOutdated;
    return _card(context, 'Tools (imagem Docker dev_tools)', [
      _status(context, known: known, outdated: _s.imageOutdated, present: present),
      const SizedBox(height: 8),
      _row('Imagem', toolsImage),
      _row('Digest em uso', _s.imageLocal ?? 'não baixada'),
      _row('Digest no GitHub (GHCR)', _s.imageRemote ?? 'desconhecido'),
      if (_s.imageCreated != null) _row('Criada em', _s.imageCreated!),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerRight,
        child: _action(
          needs: needs,
          busy: _s.imageBusy,
          label: present ? 'Atualizar imagem' : 'Baixar imagem',
          onPressed: _s.updateImage,
        ),
      ),
      if (_s.imageBusy) ...[
        LinearProgressIndicator(value: _s.imageProgress),
        if (_s.imageProgressText.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(_s.imageProgressText)),
      ],
    ]);
  }

  /// Botão cheio quando há o que atualizar; discreto quando já está em dia.
  Widget _action({required bool needs, required bool busy, required String label, required VoidCallback onPressed}) {
    final onTap = busy ? null : onPressed;
    return needs
        ? FilledButton.icon(onPressed: onTap, icon: const Icon(Icons.download), label: Text(label))
        : OutlinedButton.icon(onPressed: onTap, icon: const Icon(Icons.refresh), label: Text(label));
  }


  Widget _card(BuildContext context, String title, List<Widget> children) => Card(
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
