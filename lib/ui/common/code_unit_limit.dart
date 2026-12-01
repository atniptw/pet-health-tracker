import 'package:characters/characters.dart';
import 'package:flutter/services.dart';

/// Stops text at [maxCodeUnits] UTF-16 code units: text that grows past the
/// limit is cut to the whole characters from its start that fit, with the
/// cursor at its end. Text already over the limit can still be shortened.
class CodeUnitLimit extends TextInputFormatter {
  const CodeUnitLimit(this.maxCodeUnits);

  final int maxCodeUnits;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final length = newValue.text.length;
    if (length <= maxCodeUnits || length <= oldValue.text.length) return newValue;
    final kept = StringBuffer();
    for (final character in newValue.text.characters) {
      if (kept.length + character.length > maxCodeUnits) break;
      kept.write(character);
    }
    final text = kept.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
