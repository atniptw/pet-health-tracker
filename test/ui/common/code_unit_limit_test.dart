import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/ui/common/code_unit_limit.dart';

void main() {
  // One user-perceived character of 11 UTF-16 code units.
  const family = '👨‍👩‍👧‍👦';

  TextEditingValue value(String text) => TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );

  String edit(int max, String from, String to) =>
      CodeUnitLimit(max).formatEditUpdate(value(from), value(to)).text;

  test('text within the limit is kept', () {
    expect(edit(5, '', 'abcde'), 'abcde');
    expect(edit(22, family, family * 2), family * 2);
  });

  test('text over the limit is cut to the whole characters that fit', () {
    expect(edit(5, '', 'abcdefgh'), 'abcde');
    expect(edit(25, '', 'ab${family * 3}'), 'ab${family * 2}');
    expect(edit(12, 'a', 'a$family'), 'a$family');
    expect(edit(11, 'a', 'a$family'), 'a');
  });

  test('the cursor ends after the text that was kept', () {
    final result = const CodeUnitLimit(5).formatEditUpdate(value(''), value('abcdefgh'));
    expect(result.selection, const TextSelection.collapsed(offset: 5));
  });

  test('text already over the limit can still be shortened', () {
    expect(edit(5, 'abcdefgh', 'abcdefg'), 'abcdefg');
  });
}
