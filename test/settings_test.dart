import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:platform_app/src/settings.dart';

import 'support.dart';

void main() {
  test('as preferências do identificador anterior são levadas uma vez', () {
    final root = tempDir(addTearDown);
    final environment = {'XDG_DATA_HOME': root.path};
    File file(String id) =>
        File(p.join(root.path, id, 'shared_preferences.json'));
    Settings.migratePreferences(environment);
    expect(file('br.insper.riscv.PlatformApp').existsSync(), isFalse);
    file('br.insper.riscv.platform_app')
      ..createSync(recursive: true)
      ..writeAsStringSync('antigo');
    Settings.migratePreferences(environment);
    expect(file('br.insper.riscv.PlatformApp').readAsStringSync(), 'antigo');
    file('br.insper.riscv.PlatformApp').writeAsStringSync('novo');
    Settings.migratePreferences(environment);
    expect(file('br.insper.riscv.PlatformApp').readAsStringSync(), 'novo');
  });
}
