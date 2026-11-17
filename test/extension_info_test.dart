import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/pages/profile_picker.dart';

void main() {
  noticeTests();
  zicclsmTest();
  needsTest();
  test('toda extensão das categorias tem descrição', () {
    for (final c in coreCategories) {
      for (final e in c.$2) {
        expect(extensionInfo.containsKey(e), isTrue, reason: '$e sem descrição');
      }
    }
  });

  test('o balão junta a descrição e a observação', () {
    expect(extensionTooltip('M'), extensionInfo['M']);
    expect(extensionTooltip('Zmmul', 'Já incluída por M'),
        '${extensionInfo['Zmmul']}\nJá incluída por M');
  });
}

void noticeTests() {
  test('só a base E tem aviso de registradores', () {
    expect(baseNotice('rv32i'), isNull);
    expect(baseNotice('rv64i'), isNull);
    expect(baseNotice('rv32e'), contains('16 registradores'));
    expect(baseNotice('rv32e'), contains('ilp32e'));
    expect(baseNotice('rv64e'), contains('lp64e'));
  });
}

void zicclsmTest() {
  test('os balões são curtos e não citam outra extensão', () {
    expect(extensionInfo['Zicclsm'], 'Suporte a endereçamento desalinhado.');
    expect(extensionInfo['Zmmul'], isNot(contains('M ')));
    expect(extensionInfo['M'], 'Adiciona divisão.');
    for (final text in extensionInfo.values) {
      expect(text.length, lessThan(80), reason: text);
    }
  });
}

void needsTest() {
  test('os extras mantêm o que exigem', () {
    expect(extraNeeds['Interrupts'], ['Zicsr']);
    expect(extraNeeds['Sscofpmf'], ['Zihpm', 'Interrupts']);
  });
}
