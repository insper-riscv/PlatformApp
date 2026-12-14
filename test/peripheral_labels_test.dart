import 'package:flutter_test/flutter_test.dart';
import 'package:platform_app/src/widgets/peripheral_labels.dart';

void main() {
  test('a opção de um periférico tem o rótulo nos dois nomes', () {
    for (final name in ['rw', 'tone', 'flow_control']) {
      expect(fieldLabel('opt_$name'), isNot('opt_$name'));
      expect(fieldLabel('has_$name'), fieldLabel('opt_$name'));
    }
    expect(fieldLabel('has_banks'), 'has_banks');
  });
}
