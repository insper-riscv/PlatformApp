import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/docker_image.dart';

PullProgress _feed(List<Map<String, dynamic>> events) {
  final p = PullProgress();
  for (final e in events) {
    p.feed(e);
  }
  return p;
}

Map<String, dynamic> _ev(
  String status,
  String id, {
  int? current,
  int? total,
}) => {
  'status': status,
  'id': id,
  'progressDetail': {'current': ?current, 'total': ?total},
};

void main() {
  test('sem camadas anunciadas a fração é nula', () {
    expect(PullProgress().fraction, isNull);
    expect(PullProgress().text, contains('Preparando'));
  });

  test('o download de uma camada vale 60% e a extração 40%', () {
    final p = _feed([
      _ev('Pulling fs layer', 'a'),
      _ev('Downloading', 'a', current: 50, total: 100),
    ]);
    expect(p.fraction, closeTo(0.3, 1e-9));
    p.feed(_ev('Download complete', 'a'));
    expect(p.fraction, closeTo(0.6, 1e-9));
    p.feed(_ev('Extracting', 'a', current: 50, total: 100));
    expect(p.fraction, closeTo(0.8, 1e-9));
    p.feed(_ev('Pull complete', 'a'));
    expect(p.fraction, 1);
  });

  test('as camadas pesam o tamanho que o daemon informa', () {
    final p = _feed([
      _ev('Pulling fs layer', 'grande'),
      _ev('Pulling fs layer', 'pequena'),
      _ev('Downloading', 'grande', current: 0, total: 900),
      _ev('Downloading', 'pequena', current: 100, total: 100),
      _ev('Pull complete', 'pequena'),
    ]);
    // A pequena (100 de 1000) acabou: 10% do total, e a grande ainda não começou.
    expect(p.fraction, closeTo(0.1, 1e-9));
    final d = p.downloaded;
    expect(d.total, 1000);
    expect(d.current, 100);
  });

  test('a fração nunca passa de 1 nem diminui com bytes fora de ordem', () {
    final p = _feed([
      _ev('Pulling fs layer', 'a'),
      _ev('Downloading', 'a', current: 500, total: 100),
    ]);
    expect(p.fraction, lessThanOrEqualTo(1));
    expect(p.downloaded.current, lessThanOrEqualTo(p.downloaded.total));
  });

  test('camada que já existe conta como pronta', () {
    final p = _feed([
      _ev('Already exists', 'a'),
      _ev('Pulling fs layer', 'b'),
      _ev('Downloading', 'b', current: 0, total: 100),
    ]);
    expect(p.fraction, closeTo(0.5, 0.3));
    expect(p.layers, 2);
  });

  test('eventos sem camada não contam e terminar leva a 100%', () {
    final p = _feed([
      {'status': 'Pulling from insper-riscv/dev_tools', 'id': 'latest'},
      {'status': 'Digest: sha256:abc'},
    ]);
    expect(p.layers, 0);
    expect(p.fraction, isNull);
    p.finish();
    expect(p.fraction, 1);
  });

  test('o texto traz a porcentagem e os bytes', () {
    final p = _feed([
      _ev('Pulling fs layer', 'a'),
      _ev('Downloading', 'a', current: 1500000000, total: 3000000000),
    ]);
    expect(
      p.text,
      '30% · 2 GB de 3,0 GB baixados'.replaceFirst('2 GB', '1,5 GB'),
    );
  });

  test('formatBytes', () {
    expect(formatBytes(512), '512 B');
    expect(formatBytes(1500), '2 KB');
    expect(formatBytes(512000000), '512 MB');
    expect(formatBytes(3000000000), '3,0 GB');
  });

  test('uma imagem pequena baixada de verdade pela API do Docker', () async {
    final has = await Process.run('docker', [
      'version',
      '--format',
      '{{.Server.Version}}',
    ]).then((r) => r.exitCode == 0).catchError((_) => false);
    if (!has) {
      markTestSkipped('sem Docker');
      return;
    }
    await Process.run('docker', ['rmi', 'hello-world:latest']);
    final seen = <double?>[];
    final r = await ToolsImageInfo.pull(
      image: 'hello-world:latest',
      onProgress: (p) => seen.add(p.fraction),
    );
    expect(r.ok, isTrue, reason: '${r.out}${r.err}');
    expect(seen.last, 1);
    expect(seen.whereType<double>().every((v) => v >= 0 && v <= 1), isTrue);
    await Process.run('docker', ['rmi', 'hello-world:latest']);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
