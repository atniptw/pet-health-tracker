import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/domain/person.dart';

void main() {
  group('Person', () {
    test('people with the same fields are equal', () {
      const sam = Person(uid: 'u1', displayName: 'Sam');
      expect(sam, Person(uid: sam.uid, displayName: sam.displayName));
      expect(sam.hashCode, Person(uid: sam.uid, displayName: sam.displayName).hashCode);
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

  group('accountDisplayName', () {
    test("002-FR-012: a first sign-in's name is the account's name, trimmed", () {
      expect(accountDisplayName('  Sam Smith  '), 'Sam Smith');
    });

    test("002-FR-012: an account's name over 40 characters is cut to 40", () {
      expect(accountDisplayName('a' * 41), 'a' * 40);
      expect(accountDisplayName('🐶' * 41), '🐶' * 40);
    });

    test(
      "002-FR-012: an account's name over 400 UTF-16 code units is cut at a whole character",
      () {
        const family = '👨‍👩‍👧‍👦';
        expect(family.length, 11);
        expect(accountDisplayName(family * 40), family * 36);
      },
    );

    test("002-FR-012: a cut account's name doesn't end in a space", () {
      expect(accountDisplayName('${'a' * 39} b'), 'a' * 39);
    });

    test('002-FR-012: an account with no name, or a blank one, is named Me', () {
      expect(accountDisplayName(null), 'Me');
      expect(accountDisplayName('   '), 'Me');
    });
  });
}
