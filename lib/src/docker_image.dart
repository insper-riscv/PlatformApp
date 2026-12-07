/// A imagem `dev_tools` do Docker: o digest que está no computador, o
/// digest que o GitHub (GHCR) publica hoje e a atualização.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'tools/runner.dart';

final RegExp _digest = RegExp(r'sha256:[0-9a-f]{64}');

class ToolsImageInfo {
  /// Digest do manifesto da imagem baixada, ou null se não foi baixada.
  static Future<String?> local() async {
    final r = await _run('docker', [
      'image',
      'inspect',
      toolsImage,
      '--format',
      '{{json .RepoDigests}}',
    ]);
    if (r.exitCode != 0) return null;
    return _digest.firstMatch('${r.stdout}')?.group(0);
  }

  /// Data de criação da imagem baixada, ou null.
  static Future<String?> created() async {
    final r = await _run('docker', [
      'image',
      'inspect',
      toolsImage,
      '--format',
      '{{.Created}}',
    ]);
    if (r.exitCode != 0) return null;
    final text = '${r.stdout}'.trim();
    return text.length >= 10 ? text.substring(0, 10) : null;
  }

  /// Digest que o GHCR publica para a tag `latest`, ou null se a consulta
  /// falhou (sem rede, por exemplo).
  static Future<String?> remote() async {
    final r = await _run('docker', [
      'buildx',
      'imagetools',
      'inspect',
      toolsImage,
    ]);
    if (r.exitCode != 0) return null;
    final line = RegExp(
      r'^Digest:\s+(sha256:[0-9a-f]{64})',
      multiLine: true,
    ).firstMatch('${r.stdout}');
    return line?.group(1);
  }

  /// Baixa a imagem publicada hoje, avisando o progresso por [onProgress].
  /// Usa a API do daemon pelo socket (bytes de cada camada); sem acesso ao
  /// socket, cai no `docker pull`, sem progresso (fração nula).
  static Future<RunResult> pull({
    String? image,
    void Function(PullProgress progress)? onProgress,
  }) async {
    image ??= toolsImage;
    final viaApi = await _pullViaApi(image, onProgress);
    if (viaApi != null) return viaApi;
    final r = await _run('docker', [
      'pull',
      image,
    ], timeout: const Duration(minutes: 30));
    return RunResult(r.exitCode, '${r.stdout}', '${r.stderr}');
  }

  /// O socket do Docker, ou null se não existe.
  static String? get _socketPath {
    for (final p in [
      '/var/run/docker.sock',
      '${Platform.environment['XDG_RUNTIME_DIR'] ?? ''}/docker.sock',
    ]) {
      if (File(p).existsSync()) return p;
    }
    return null;
  }

  static Future<RunResult?> _pullViaApi(
    String image,
    void Function(PullProgress progress)? onProgress,
  ) async {
    final socket = _socketPath;
    if (socket == null) return null;
    final progress = PullProgress();
    final log = StringBuffer();
    final client = HttpClient()
      ..connectionFactory = (uri, proxyHost, proxyPort) => Socket.startConnect(
        InternetAddress(socket, type: InternetAddressType.unix),
        0,
      );
    try {
      final slash = image.lastIndexOf(':');
      final name = image.substring(0, slash);
      final tag = image.substring(slash + 1);
      final request = await client.postUrl(
        Uri.parse('http://localhost/images/create?fromImage=$name&tag=$tag'),
      );
      final response = await request.close();
      if (response.statusCode != 200) return null;
      String? error;
      await for (final line
          in response.transform(utf8.decoder).transform(const LineSplitter())) {
        if (line.trim().isEmpty) continue;
        final event = jsonDecode(line);
        if (event is! Map<String, dynamic>) continue;
        if (event['error'] != null) error = '${event['error']}';
        log.writeln(event['status'] ?? event['error'] ?? '');
        progress.feed(event);
        onProgress?.call(progress);
      }
      if (error != null) return RunResult(1, '$log', error);
      progress.finish();
      onProgress?.call(progress);
      return RunResult(0, '$log', '');
    } on Exception {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<ProcessResult> _run(
    String exe,
    List<String> args, {
    Duration timeout = const Duration(seconds: 25),
  }) async {
    try {
      return await Process.run(exe, args).timeout(timeout);
    } on TimeoutException {
      return ProcessResult(0, 124, '', 'tempo esgotado');
    } on ProcessException catch (e) {
      return ProcessResult(0, 127, '', e.message);
    }
  }
}

/// O progresso de um `docker pull`, somado das camadas: cada camada baixa e
/// depois é extraída, e o peso dela é o tamanho que o daemon informa.
class PullProgress {
  final Map<String, _Layer> _layers = {};
  bool _finished = false;

  /// Alimenta com um evento do daemon (uma linha do fluxo JSON).
  void feed(Map<String, dynamic> event) {
    final id = event['id'];
    final status = '${event['status'] ?? ''}';
    if (id is! String ||
        id == 'latest' ||
        !_layers.containsKey(id) && !_isLayerStatus(status)) {
      return;
    }
    final layer = _layers.putIfAbsent(id, _Layer.new);
    final detail = event['progressDetail'];
    final current = detail is Map && detail['current'] is int
        ? detail['current'] as int
        : null;
    final total = detail is Map && detail['total'] is int
        ? detail['total'] as int
        : null;
    switch (status) {
      case 'Downloading':
        layer.dlCurrent = current ?? layer.dlCurrent;
        layer.dlTotal = total ?? layer.dlTotal;
      case 'Download complete' || 'Verifying Checksum':
        layer.dlDone = true;
      case 'Extracting':
        layer.dlDone = true;
        layer.exCurrent = current ?? layer.exCurrent;
        layer.exTotal = total ?? layer.exTotal;
      case 'Pull complete' || 'Already exists':
        layer.dlDone = true;
        layer.done = true;
    }
  }

  static bool _isLayerStatus(String s) => const {
    'Pulling fs layer',
    'Waiting',
    'Downloading',
    'Download complete',
    'Verifying Checksum',
    'Extracting',
    'Pull complete',
    'Already exists',
  }.contains(s);

  /// Terminou o pull.
  void finish() => _finished = true;

  /// Quantas camadas o daemon anunciou.
  int get layers => _layers.length;

  /// Bytes baixados e total conhecido até agora (só das camadas que já informaram tamanho).
  ({int current, int total}) get downloaded {
    var c = 0, t = 0;
    for (final l in _layers.values) {
      final total = l.dlTotal ?? 0;
      t += total;
      c += l.dlDone ? total : l.dlCurrent.clamp(0, total);
    }
    return (current: c, total: t);
  }

  /// Fração concluída, de 0 a 1; null enquanto o daemon não anunciou camadas.
  /// Download vale 60% e extração 40% de cada camada, e cada camada pesa o
  /// seu tamanho (as sem tamanho ainda pesam a média das que têm).
  double? get fraction {
    if (_finished) return 1;
    if (_layers.isEmpty) return null;
    final sized = _layers.values.where((l) => (l.dlTotal ?? 0) > 0).toList();
    final avg = sized.isEmpty
        ? 1
        : sized.fold<int>(0, (s, l) => s + l.dlTotal!) / sized.length;
    var weighted = 0.0, weights = 0.0;
    for (final l in _layers.values) {
      final w = (l.dlTotal ?? 0) > 0 ? l.dlTotal!.toDouble() : avg.toDouble();
      weights += w;
      weighted += w * l.fraction;
    }
    return weights == 0 ? null : (weighted / weights).clamp(0.0, 1.0);
  }

  /// Texto curto do andamento: "42% · 1,2 GB de 3,0 GB".
  String get text {
    final f = fraction;
    if (f == null) return 'Preparando o download…';
    final d = downloaded;
    final pct = '${(f * 100).floor()}%';
    return d.total == 0
        ? pct
        : '$pct · ${formatBytes(d.current)} de ${formatBytes(d.total)} baixados';
  }
}

class _Layer {
  int? dlTotal;
  int dlCurrent = 0;
  bool dlDone = false;
  int? exTotal;
  int exCurrent = 0;
  bool done = false;

  double get fraction {
    if (done) return 1;
    final dl = dlDone
        ? 1.0
        : (dlTotal == null || dlTotal == 0
              ? 0.0
              : (dlCurrent / dlTotal!).clamp(0.0, 1.0));
    final ex = exTotal == null || exTotal == 0
        ? 0.0
        : (exCurrent / exTotal!).clamp(0.0, 1.0);
    return 0.6 * dl + 0.4 * ex;
  }
}

/// Bytes em texto legível: "512 MB", "3,0 GB".
String formatBytes(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = bytes.toDouble();
  var i = 0;
  while (v >= 1000 && i < units.length - 1) {
    v /= 1000;
    i++;
  }
  final s = i < 3
      ? v.toStringAsFixed(0)
      : v.toStringAsFixed(1).replaceAll('.', ',');
  return '$s ${units[i]}';
}
