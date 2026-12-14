import 'package:characters/characters.dart';

/// The longest name, in user-perceived characters.
const maxNameLength = 40;

/// The most UTF-16 code units in a name, what the Firestore rules'
/// `string.size()` counts.
const maxNameCodeUnits = 400;

/// [name] unchanged; throws [ArgumentError] unless it is 1–40 characters and
/// at most 400 UTF-16 code units.
String checkedNameLength(String name) {
  final length = name.characters.length;
  if (length < 1 || length > maxNameLength || name.length > maxNameCodeUnits) {
    throw ArgumentError('Must be 1–$maxNameLength characters', 'name');
  }
  return name;
}

/// [name] cut at whole characters to 40 characters and 400 UTF-16 code units.
String cutToNameLimits(String name) {
  var cut = name.characters.take(maxNameLength);
  while (cut.string.length > maxNameCodeUnits) {
    cut = cut.skipLast(1);
  }
  return cut.string;
}

/// Orders items by name ignoring case (`toLowerCase()`), then by id, so items
/// with the same name keep their places.
Comparator<T> byName<T>({required String Function(T) name, required String Function(T) id}) {
  return (a, b) {
    final byName = name(a).toLowerCase().compareTo(name(b).toLowerCase());
    return byName != 0 ? byName : id(a).compareTo(id(b));
  };
}
