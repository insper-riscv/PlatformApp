/// Software-language choices are independent of the hardware's CPU selection.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'tools.dart';

enum SoftwareLanguage {
  hardware('Somente hardware'),
  c('C'),
  rust('Rust');

  const SoftwareLanguage(this.label);
  final String label;
}

String? softwareProfileProblem(SoftwareLanguage language, String profile) {
  if (language == SoftwareLanguage.hardware || profile.startsWith('rv32i')) {
    return null;
  }
  return 'Projetos C/Rust usam atualmente a ABI RV32I. Escolha uma base RV32I ou crie somente o hardware.';
}

bool hasSoftware(Project project) =>
    File(p.join(project.folder, 'rv32.toml')).existsSync();

Future<RunResult> createSoftware(
  Project project,
  SoftwareLanguage language,
  ToolsRunner runner,
) async {
  try {
    final data = await rootBundle.load('assets/sdk-workspace.tar.gz');
    return await runner.createSoftware(
      project,
      language.name,
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  } on Exception catch (error) {
    return RunResult(1, '', 'Não foi possível criar o software: $error');
  }
}

Future<RunResult> createHardware(
  String folder,
  String repo,
  List<String> arguments,
  ToolsRunner runner,
) async {
  try {
    final data = await rootBundle.load('assets/sdk-workspace.tar.gz');
    return await runner.createHardware(
      folder,
      repo,
      arguments,
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  } on Exception catch (error) {
    return RunResult(1, '', 'Não foi possível criar o hardware: $error');
  }
}

class SoftwareLanguagePicker extends StatelessWidget {
  const SoftwareLanguagePicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.allowHardware = true,
  });

  final SoftwareLanguage value;
  final ValueChanged<SoftwareLanguage>? onChanged;
  final bool allowHardware;

  @override
  Widget build(BuildContext context) =>
      DropdownButtonFormField<SoftwareLanguage>(
        key: const ValueKey('software-language'),
        initialValue: value,
        decoration: const InputDecoration(labelText: 'Software da aplicação'),
        items: [
          for (final language in SoftwareLanguage.values)
            if (allowHardware || language != SoftwareLanguage.hardware)
              DropdownMenuItem(value: language, child: Text(language.label)),
        ],
        onChanged: onChanged == null
            ? null
            : (language) {
                if (language != null) onChanged!(language);
              },
      );
}
