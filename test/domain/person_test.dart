import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/domain/person.dart';

void main() {
  group('Person', () {
    test('people with the same fields are equal', () {
      expect(
        const Person(uid: 'u1', displayName: 'Sam'),
        const Person(uid: 'u1', displayName: 'Sam'),
      );
      expect(
        const Person(uid: 'u1', displayName: 'Sam').hashCode,
        const Person(uid: 'u1', displayName: 'Sam').hashCode,
      );
    });

    test('people differing in any field are not equal', () {
      const sam = Person(uid: 'u1', displayName: 'Sam');
      expect(sam, isNot(const Person(uid: 'u2', displayName: 'Sam')));
      expect(sam, isNot(const Person(uid: 'u1', displayName: 'Alex')));
    });
  });

  group('validDisplayName', () {
    test('002-FR-012: a chosen name is trimmed', () {
      expect(validDisplayName('  Sam  '), 'Sam');
    });

    test('002-FR-012: a name of 1 to 40 characters is accepted', () {
      expect(validDisplayName('S'), 'S');
      expect(validDisplayName('a' * 40), 'a' * 40);
      expect(validDisplayName('🐶' * 40), '🐶' * 40);
    });

    test('002-FR-012: an empty, blank or 41-character name is refused', () {
      expect(() => validDisplayName(''), throwsArgumentError);
      expect(() => validDisplayName('   '), throwsArgumentError);
      expect(() => validDisplayName('a' * 41), throwsArgumentError);
    });
  });
}
