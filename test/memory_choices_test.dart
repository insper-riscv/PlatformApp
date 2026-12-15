import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/memory_types.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/tools/models.dart';
import 'package:platform_app/src/widgets/memory_form.dart';

import 'support.dart';

BoardInfo _board([String name = 'de0-cv']) =>
    BaseDescription(fixtureData('describe')).board(name)!;

PendingDocument _document() => PendingDocument(
  deepCopy(fixtureData('show')['document']) as Map<String, dynamic>,
);

Map<dynamic, dynamic> _at(PendingDocument pending, String side) =>
    valueAt(pending.current, ['memory', side, 0])! as Map;

Object? _cache(PendingDocument pending, String side) =>
    _at(pending, side)['cache'];

/// O documento de um arquivo antigo: dados em blocos, sem cache.
PendingDocument _onchipFile() {
  final document =
      deepCopy(fixtureData('show')['document']) as Map<String, dynamic>;
  final data = valueAt(document, ['memory', 'data', 0]) as Map<String, dynamic>;
  data
    ..['type'] = 'onchip'
    ..['on_bus'] = false
    ..['size'] = '16K'
    ..remove('cache');
  return PendingDocument(document);
}

Future<void> _show(
  WidgetTester tester,
  PendingDocument pending, {
  int? bankStep,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: StatefulBuilder(
        builder: (context, setState) => SingleChildScrollView(
          child: MemoryForm(
            pending: pending,
            onChanged: () => setState(() {}),
            hasBoard: true,
            board: _board(),
            onchipWithBus: true,
            bankStep: bankStep,
          ),
        ),
      ),
    ),
  ),
);

Future<void> _tap(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.tap(find.byKey(key));
  await tester.pump();
}

bool _on(WidgetTester tester, Key key) =>
    tester.widget<SwitchListTile>(find.byKey(key)).value;

void main() {
  group('a cache fica como a pessoa a deixou', () {
    test('ligada com um valor, volta com ele ao trocar de tipo e voltar', () {
      final pending = _document();
      pending.set(['memory', 'instructions', 0, 'cache', 'size_bits'], 8192);
      rememberCache(pending, 'instructions');
      final board = _board();
      setMemoryType(pending, board, 'instructions', 'onchip');
      expect(_cache(pending, 'instructions'), isNull);
      expect(cacheWanted(pending, 'instructions'), isTrue);
      setMemoryType(pending, board, 'instructions', 'sdram');
      expect(_cache(pending, 'instructions'), {'size_bits': 8192});
      setMemoryType(pending, board, 'instructions', 'emulated');
      expect(_cache(pending, 'instructions'), {'size_bits': 8192});
    });

    test('desligada continua desligada ao trocar de tipo', () {
      final pending = _document();
      final board = _board();
      setCache(pending, 'data', 0, false);
      expect(_cache(pending, 'data'), isNull);
      for (final type in ['onchip', 'emulated', 'sdram']) {
        setMemoryType(pending, board, 'data', type);
        expect(_cache(pending, 'data'), isNull, reason: type);
      }
      // Ligar de novo devolve o que ela tinha.
      setCache(pending, 'data', 0, true);
      expect(_cache(pending, 'data'), {'size_bits': 32768});
    });

    test('desligar guarda o valor e ligar o devolve', () {
      final pending = _document();
      pending.set(['memory', 'data', 0, 'cache', 'size_bits'], 4096);
      rememberCache(pending, 'data');
      setCache(pending, 'data', 0, false);
      expect(_cache(pending, 'data'), isNull);
      setCache(pending, 'data', 0, true);
      expect(_cache(pending, 'data'), {'size_bits': 4096});
    });

    test('o padrão só vale quando nunca houve valor', () {
      final pending = _onchipFile();
      setMemoryType(pending, _board(), 'data', 'sdram');
      // O arquivo não tinha cache nos dados: ela não liga sozinha.
      expect(_cache(pending, 'data'), isNull);
      setCache(pending, 'data', 0, true);
      expect(_cache(pending, 'data'), {'size_bits': 4096});
    });

    test('o arquivo que tinha cache a mantém ao trocar e voltar', () {
      final pending = _document();
      final board = _board();
      setMemoryType(pending, board, 'data', 'onchip');
      setMemoryType(pending, board, 'data', 'sdram');
      expect(_cache(pending, 'data'), {'size_bits': 32768});
      expect(pending.dirty, isFalse);
    });

    test('um valor mudado fica nas alterações e volta ao trocar', () {
      final pending = _document();
      final board = _board();
      pending.set(['memory', 'data', 0, 'cache', 'size_bits'], 16384);
      rememberCache(pending, 'data');
      setMemoryType(pending, board, 'data', 'emulated');
      setMemoryType(pending, board, 'data', 'onchip');
      setMemoryType(pending, board, 'data', 'sdram');
      expect(_cache(pending, 'data'), {'size_bits': 16384});
    });
  });

  group('os campos de uma memória voltam com o tipo', () {
    test('o tamanho de um tipo volta ao voltar para ele', () {
      final pending = _document();
      final board = _board();
      pending.set(['memory', 'data', 0, 'size'], '32M');
      setMemoryType(pending, board, 'data', 'onchip');
      expect(_at(pending, 'data')['size'], isNot('32M'));
      setMemoryType(pending, board, 'data', 'sdram');
      expect(_at(pending, 'data')['size'], '32M');
    });

    test('o armazenamento em LUTs volta com o tipo', () {
      final pending = _document();
      final board = _board();
      setMemoryType(pending, board, 'data', 'onchip');
      setStorage(pending, board, 'data', 0, 'lut');
      setMemoryType(pending, board, 'data', 'sdram');
      expect(_at(pending, 'data').containsKey('storage'), isFalse);
      setMemoryType(pending, board, 'data', 'onchip');
      expect(_at(pending, 'data')['storage'], 'lut');
    });

    test('a anotação some com as alterações descartadas', () {
      final pending = _document();
      setCache(pending, 'data', 0, false);
      final fresh = _document();
      expect(cacheWanted(fresh, 'data'), isNull);
    });
  });

  group('na tela', () {
    testWidgets('a cache e os bancos A/B sobrevivem a sair e voltar', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1100, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pending = _document();
      await _show(tester, pending);
      await _tap(tester, const ValueKey('cache-data-0'));
      await _tap(tester, const ValueKey('flash-banks'));
      expect(_on(tester, const ValueKey('cache-data-0')), isFalse);
      expect(_on(tester, const ValueKey('flash-banks')), isFalse);
      // Sai da página e volta: o formulário é recriado sobre o mesmo documento.
      await tester.pumpWidget(const SizedBox());
      await _show(tester, pending);
      expect(_on(tester, const ValueKey('cache-data-0')), isFalse);
      expect(_on(tester, const ValueKey('flash-banks')), isFalse);
      // Trocar o tipo e voltar não liga a cache de novo.
      await _tap(tester, const ValueKey('type-data-onchip'));
      expect(find.byKey(const ValueKey('cache-data-0')), findsNothing);
      await _tap(tester, const ValueKey('type-data-sdram'));
      expect(_on(tester, const ValueKey('cache-data-0')), isFalse);
      expect(_on(tester, const ValueKey('flash-banks')), isFalse);
    });

    testWidgets('a cache ligada com um valor volta com ele', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pending = _document();
      await _show(tester, pending);
      await tester.enterText(
        find.byKey(const ValueKey('cache-size-data-0')),
        '8192',
      );
      await tester.pump();
      await _tap(tester, const ValueKey('type-data-onchip'));
      await tester.pumpWidget(const SizedBox());
      await _show(tester, pending);
      await _tap(tester, const ValueKey('type-data-sdram'));
      expect(_on(tester, const ValueKey('cache-data-0')), isTrue);
      expect(_cache(pending, 'data'), {'size_bits': 8192});
    });

    testWidgets('os bancos A/B ligados não mudam ao mexer em outros campos', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1100, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pending = _document();
      await _show(tester, pending);
      expect(_on(tester, const ValueKey('flash-banks')), isTrue);
      await _tap(tester, const ValueKey('type-instructions-onchip'));
      await _tap(tester, const ValueKey('cache-data-0'));
      await tester.enterText(find.byKey(const ValueKey('size-data-0')), '32M');
      await tester.pump();
      expect(_on(tester, const ValueKey('flash-banks')), isTrue);
      expect(valueAt(pending.current, ['instr_banks', 'banks']), isNotNull);
    });

    testWidgets('com os bancos A/B o tamanho sobe ao mínimo de dois setores', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1100, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pending = _document();
      await _show(tester, pending);
      expect(_on(tester, const ValueKey('flash-banks')), isTrue);
      const path = ['memory', 'instructions', 0, 'size'];
      // Um setor só deixaria o banco B sem lugar para um programa.
      await tester.enterText(
        find.byKey(const ValueKey('size-instructions-0')),
        '4K',
      );
      await tester.pump();
      expect(valueAt(pending.current, path), '8K');
      // O que não é múltiplo do setor sobe ao próximo múltiplo.
      await tester.enterText(
        find.byKey(const ValueKey('size-instructions-0')),
        '10K',
      );
      await tester.pump();
      expect(valueAt(pending.current, path), '12K');
      // Um tamanho que serve fica como está.
      await tester.enterText(
        find.byKey(const ValueKey('size-instructions-0')),
        '64K',
      );
      await tester.pump();
      expect(valueAt(pending.current, path), '64K');
    });

    testWidgets('ligar os bancos A/B sobe uma memória pequena demais', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1100, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pending = _document();
      await _show(tester, pending);
      await _tap(tester, const ValueKey('flash-banks'));
      expect(_on(tester, const ValueKey('flash-banks')), isFalse);
      await tester.enterText(
        find.byKey(const ValueKey('size-instructions-0')),
        '4K',
      );
      await tester.pump();
      // Sem bancos, 4K é o que a pessoa escreveu.
      expect(
        valueAt(pending.current, ['memory', 'instructions', 0, 'size']),
        '4K',
      );
      await _tap(tester, const ValueKey('flash-banks'));
      expect(_on(tester, const ValueKey('flash-banks')), isTrue);
      expect(
        valueAt(pending.current, ['memory', 'instructions', 0, 'size']),
        '8K',
      );
    });

    testWidgets('sem apagar setores os bancos vêm em múltiplos de 1K', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1100, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pending = _document();
      await _show(tester, pending, bankStep: 1024);
      await _tap(tester, const ValueKey('type-instructions-onchip'));
      const path = ['memory', 'instructions', 0, 'size'];
      for (final (typed, kept) in [('1K', '2K'), ('10K', '10K')]) {
        await tester.enterText(
          find.byKey(const ValueKey('size-instructions-0')),
          typed,
        );
        await tester.pump();
        expect(valueAt(pending.current, path), kept);
      }
    });

    testWidgets('o lápis escreve auto nos endereços das memórias', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1100, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pending = _document();
      await _show(tester, pending);
      for (final side in ['instructions', 'data']) {
        await _tap(tester, ValueKey('auto-$side-0'));
        expect(valueAt(pending.current, ['memory', side, 0, 'base']), 'auto');
      }
    });

    testWidgets('mexer nos bancos não apaga outra edição de flash', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1100, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pending = _document();
      pending.set(['instr_banks', 'region'], 'OUTRA');
      await _show(tester, pending);
      await _tap(tester, const ValueKey('flash-banks'));
      expect(valueAt(pending.current, ['instr_banks', 'region']), 'OUTRA');
    });

    testWidgets('abrir um projeto do arquivo não muda nada', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pending = _document();
      await _show(tester, pending);
      expect(pending.dirty, isFalse);
      expect(_on(tester, const ValueKey('cache-data-0')), isTrue);
      expect(_on(tester, const ValueKey('cache-instructions-0')), isTrue);
    });
  });
}
