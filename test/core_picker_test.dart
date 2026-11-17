import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/pages/profile_picker.dart';
import 'package:platform_app/src/profile_matrix.dart';

/// Matriz pequena com as mesmas regras do Core: Zicntr e Zihpm incluem
/// Zicsr e por isso excluem Zicsr; os dois podem vir juntos.
ProfileMatrix _matrix() {
  const exts = ['Zicsr', 'Zicntr', 'Zihpm'];
  final valid = <String>{};
  for (var mask = 0; mask < 8; mask++) {
    final s = {for (var i = 0; i < 3; i++) if (mask & (1 << i) != 0) exts[i]};
    if (s.contains('Zicsr') && (s.contains('Zicntr') || s.contains('Zihpm'))) continue;
    valid.add('rv32i${s.map((e) => '_${e.toLowerCase()}').join()}');
  }
  return ProfileMatrix(['rv32i', 'rv32e', 'rv64i', 'rv64e'], exts, valid,
      implies: {'Zicntr': {'Zicsr'}, 'Zihpm': {'Zicsr'}});
}

class _Harness extends StatefulWidget {
  const _Harness(this.matrix);
  final ProfileMatrix matrix;
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  String profile = 'rv32i';
  Set<String> extras = {};
  @override
  Widget build(BuildContext context) => MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CorePicker(
              matrix: widget.matrix,
              profile: profile,
              extras: extras,
              onChanged: (p, e) => setState(() {
                profile = p;
                extras = e;
              }),
            ),
          ),
        ),
      );
}

FilterChip _chip(WidgetTester t, String label) =>
    t.widget<FilterChip>(find.widgetWithText(FilterChip, label));

void main() {
  moreTests();
  forcedTests();
  testWidgets('Interrupts liga o Zicsr sozinho e o trava', (t) async {
    await t.pumpWidget(_Harness(_matrix()));
    expect(_chip(t, 'Interrupts').onSelected, isNotNull, reason: 'Interrupts já pode ser clicado');
    await t.tap(find.text('Interrupts'));
    await t.pump();
    expect(_chip(t, 'Interrupts').selected, isTrue);
    expect(_chip(t, 'Zicsr').selected, isTrue);
    expect(_chip(t, 'Zicsr').onSelected, isNull, reason: 'Zicsr travado enquanto Interrupts está ligado');
  });

  testWidgets('Sscofpmf liga Zihpm e Interrupts sozinho', (t) async {
    await t.pumpWidget(_Harness(_matrix()));
    expect(_chip(t, 'Sscofpmf').onSelected, isNotNull, reason: 'Sscofpmf já pode ser clicado');
    await t.tap(find.text('Sscofpmf'));
    await t.pump();
    for (final e in ['Sscofpmf', 'Interrupts', 'Zihpm', 'Zicsr']) {
      expect(_chip(t, e).selected, isTrue, reason: '$e deve estar marcado');
    }
    expect(_chip(t, 'Interrupts').onSelected, isNull);
    expect(_chip(t, 'Zihpm').onSelected, isNull);
  });

  testWidgets('desligar o Interrupts destrava o Zicsr, que continua marcado', (t) async {
    await t.pumpWidget(_Harness(_matrix()));
    await t.tap(find.text('Interrupts'));
    await t.pump();
    await t.tap(find.text('Interrupts'));
    await t.pump();
    expect(_chip(t, 'Interrupts').selected, isFalse);
    expect(_chip(t, 'Zicsr').selected, isTrue);
    expect(_chip(t, 'Zicsr').onSelected, isNotNull);
  });

  testWidgets('Zihpm antes do Interrupts: o Zicsr já vem incluído', (t) async {
    await t.pumpWidget(_Harness(_matrix()));
    await t.tap(find.text('Zihpm'));
    await t.pump();
    await t.tap(find.text('Interrupts'));
    await t.pump();
    expect(_chip(t, 'Interrupts').selected, isTrue);
    expect(_chip(t, 'Zicsr').selected, isTrue);
  });
}

void moreTests() {
  testWidgets('tirar o Zicntr, que dava o Zicsr, mantém o Interrupts com Zicsr explícito', (t) async {
    await t.pumpWidget(_Harness(_matrix()));
    await t.tap(find.text('Zicntr'));
    await t.pump();
    await t.tap(find.text('Interrupts'));
    await t.pump();
    await t.tap(find.text('Zicntr'));
    await t.pump();
    expect(_chip(t, 'Interrupts').selected, isTrue);
    expect(_chip(t, 'Zicsr').selected, isTrue);
    expect(_chip(t, 'Zicntr').selected, isFalse);
  });
}

void forcedTests() {
  testWidgets('extensão exigida pelo projeto fica marcada e travada', (t) async {
    final m = ProfileMatrix(['rv32i', 'rv32e', 'rv64i', 'rv64e'], ['Zicsr', 'Zifencei'], {
      'rv32i', 'rv32i_zicsr', 'rv32i_zifencei', 'rv32i_zicsr_zifencei',
      'rv32e', 'rv32e_zifencei', 'rv32e_zicsr', 'rv32e_zicsr_zifencei',
    });
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: _ForcedHarness(m),
        ),
      ),
    ));
    expect(_chip(t, 'Zifencei').selected, isTrue);
    expect(_chip(t, 'Zifencei').onSelected, isNull);
    // Trocar de base mantém o Zifencei.
    await t.tap(find.text('RV32E'));
    await t.pump();
    expect(_chip(t, 'Zifencei').selected, isTrue);
    await t.tap(find.text('Zicsr'));
    await t.pump();
    expect(_chip(t, 'Zicsr').selected, isTrue);
    expect(_chip(t, 'Zifencei').selected, isTrue);
  });
}

class _ForcedHarness extends StatefulWidget {
  const _ForcedHarness(this.matrix);
  final ProfileMatrix matrix;
  @override
  State<_ForcedHarness> createState() => _ForcedHarnessState();
}

class _ForcedHarnessState extends State<_ForcedHarness> {
  String profile = 'rv32i_zifencei';
  @override
  Widget build(BuildContext context) => CorePicker(
        matrix: widget.matrix,
        profile: profile,
        extras: const {},
        forced: const {'Zifencei': 'A memória de inicialização executa fence.i'},
        onChanged: (p, e) => setState(() => profile = p),
      );
}
