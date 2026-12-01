import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/domain/names.dart';

void main() {
  // One user-perceived character of 11 UTF-16 code units.
  const family = '👨‍👩‍👧‍👦';
  // One user-perceived character of 2 UTF-16 code units.
  const dog = '🐶';

  group('checkedNameLength', () {
    test('a name of 1–40 characters and up to 400 UTF-16 code units is kept', () {
      expect(checkedNameLength('a'), 'a');
      expect(checkedNameLength('a' * 40), 'a' * 40);
      final longest = '${family * 36}${dog * 2}';
      expect(longest.length, 400);
      expect(checkedNameLength(longest), longest);
    });

    test('a name of 40 characters or fewer over 400 UTF-16 code units is refused', () {
      final justOver = '${family * 36}${dog * 2}a';
      expect(justOver.length, 401);
      expect(() => checkedNameLength(justOver), throwsArgumentError);
      expect(() => checkedNameLength(family * 40), throwsArgumentError);
    });

    test('an empty name or one over 40 characters is refused', () {
      expect(() => checkedNameLength(''), throwsArgumentError);
      expect(() => checkedNameLength('a' * 41), throwsArgumentError);
    });

    test('every refusal gives the same length error', () {
      for (final name in ['', 'a' * 41, family * 40]) {
        expect(
          () => checkedNameLength(name),
          throwsA(
            isA<ArgumentError>()
                .having((error) => error.name, 'name', 'name')
                .having((error) => error.message, 'message', 'Must be 1–40 characters'),
          ),
        );
      }
    });
  });
}
