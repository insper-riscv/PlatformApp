/// A pasta de um projeto novo: o app só cria em pasta ausente ou vazia, e uma
/// criação que falha apaga só o que ela mesma escreveu.
library;

import 'dart:io';

/// Há algo em [folder] que uma criação nova apagaria ou misturaria: um arquivo
/// com esse nome ou uma pasta com conteúdo.
bool folderTaken(String folder) => switch (FileSystemEntity.typeSync(folder)) {
      FileSystemEntityType.notFound => false,
      FileSystemEntityType.directory => Directory(folder).listSync().isNotEmpty,
      _ => true,
    };

/// Desfaz uma criação que falhou em [folder], que estava ausente ou vazia
/// antes dela. [existed] diz se a pasta já existia: nesse caso ela fica, vazia.
void removeFailedProject(String folder, {required bool existed}) {
  final directory = Directory(folder);
  if (!directory.existsSync()) return;
  if (!existed) {
    directory.deleteSync(recursive: true);
    return;
  }
  for (final entry in directory.listSync(followLinks: false)) {
    entry.deleteSync(recursive: true);
  }
}
