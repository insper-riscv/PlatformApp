import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/tools.dart';

void main() {
  test('o identificador segue o do new-project do Tools', () {
    expect(slugify('Minha Placa'), 'minha-placa');
    expect(slugify('Teste'), 'teste');
    expect(slugify('  DE0-CV  Teste_2 '), 'de0-cv-teste-2');
    // º e ª viram o e a, como na decomposição Unicode do Tools.
    expect(slugify('Placa Nº 3'), 'placa-no-3');
    expect(slugify('Ação Rápida'), 'acao-rapida');
    expect(slugify('a---b'), 'a-b');
    expect(slugify('a_b c-d'), 'a-b-c-d');
  });

  test('os caracteres que o Tools recusa também são recusados aqui', () {
    for (final bad in ['a/b', 'a.b', "a'b", 'a"b', r'a$b', 'a;b', 'a:b', 'a\tb', 'a\nb', 'a b!']) {
      expect(slugify(bad), isEmpty, reason: bad);
    }
    expect(slugify(''), isEmpty);
    expect(slugify('   '), isEmpty);
  });

  test('o identificador precisa começar por letra', () {
    expect(slugify('3 portas'), isEmpty);
    expect(slugify('-abc'), 'abc');
    expect(slugify('_abc'), 'abc');
    expect(slugify('12'), isEmpty);
  });

  test('validName', () {
    expect(validName(slugify('Minha Placa')), isTrue);
    expect(validName(slugify('3 portas')), isFalse);
    expect(validName(slugify('!!!')), isFalse);
  });
}
