import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/household.dart';

void main() {
  group('ExistingType', () {
    test('holds the type id', () {
      expect(ExistingType('vomiting').typeId, 'vomiting');
    });

    test('choices of the same type are equal', () {
      expect(ExistingType('vomiting'), ExistingType('vomiting'));
      expect(ExistingType('vomiting').hashCode, ExistingType('vomiting').hashCode);
    });

    test('choices of different types are not equal', () {
      expect(ExistingType('vomiting'), isNot(ExistingType('seizure')));
    });
  });

  group('NewTypeName', () {
    test('holds the name as typed', () {
      expect(NewTypeName(' Ear shaking ').name, ' Ear shaking ');
    });

    test('choices of the same name are equal', () {
      expect(NewTypeName('Ear shaking'), NewTypeName('Ear shaking'));
      expect(NewTypeName('Ear shaking').hashCode, NewTypeName('Ear shaking').hashCode);
    });

    test('choices of different names are not equal', () {
      expect(NewTypeName('Ear shaking'), isNot(NewTypeName('Ear scratching')));
    });
  });

  test('an existing type and a new name with the same text are not equal', () {
    expect(ExistingType('vomiting'), isNot(NewTypeName('vomiting')));
    expect(NewTypeName('vomiting'), isNot(ExistingType('vomiting')));
  });
  group('SignedIn', () {
    test('says whether it was the first sign-in', () {
      expect(const SignedIn(firstTime: true).firstTime, isTrue);
      expect(const SignedIn(firstTime: false).firstTime, isFalse);
    });

    test('sign-ins alike are equal, and a first and a later one are not', () {
      const first = SignedIn(firstTime: true);

      expect(first, SignedIn(firstTime: first.firstTime));
      expect(first.hashCode, SignedIn(firstTime: first.firstTime).hashCode);
      expect(const SignedIn(firstTime: true), isNot(const SignedIn(firstTime: false)));
    });
  });

  test('SignInMethod is Google or Apple', () {
    expect(SignInMethod.values, [SignInMethod.google, SignInMethod.apple]);
  });

  group('SamePetQuestion', () {
    const question = SamePetQuestion(
      phonePetId: 'p1',
      phonePetName: 'Rex',
      householdPetId: 'h-p1',
      householdPetName: 'rex',
    );

    test('holds the phone pet and the household pet', () {
      expect(question.phonePetId, 'p1');
      expect(question.phonePetName, 'Rex');
      expect(question.householdPetId, 'h-p1');
      expect(question.householdPetName, 'rex');
    });

    test('questions about the same pets are equal', () {
      final same = SamePetQuestion(
        phonePetId: question.phonePetId,
        phonePetName: question.phonePetName,
        householdPetId: question.householdPetId,
        householdPetName: question.householdPetName,
      );

      expect(question, same);
      expect(question.hashCode, same.hashCode);
    });

    test('questions differing in any field are not equal', () {
      const others = [
        SamePetQuestion(
          phonePetId: 'p2',
          phonePetName: 'Rex',
          householdPetId: 'h-p1',
          householdPetName: 'rex',
        ),
        SamePetQuestion(
          phonePetId: 'p1',
          phonePetName: 'Max',
          householdPetId: 'h-p1',
          householdPetName: 'rex',
        ),
        SamePetQuestion(
          phonePetId: 'p1',
          phonePetName: 'Rex',
          householdPetId: 'h-p2',
          householdPetName: 'rex',
        ),
        SamePetQuestion(
          phonePetId: 'p1',
          phonePetName: 'Rex',
          householdPetId: 'h-p1',
          householdPetName: 'Max',
        ),
      ];

      for (final other in others) {
        expect(question, isNot(other));
      }
    });
  });

  test('StillOwner names the households the person owns', () {
    const owned = [
      Household(id: 'h1', name: 'Home', ownerId: 'u1'),
      Household(id: 'h2', name: 'Farm', ownerId: 'u1'),
    ];

    final error = StillOwner(List.of(owned));

    expect(error, isA<Exception>());
    expect(error.households, owned);
  });

  group('InviteRefused', () {
    test('says why the invite was refused', () {
      for (final reason in InviteRefusal.values) {
        final error = InviteRefused(reason);

        expect(error, isA<Exception>());
        expect(error.reason, reason);
      }
    });

    test('the reasons are used, cancelled, expired and not an invite', () {
      expect(InviteRefusal.values, [
        InviteRefusal.used,
        InviteRefusal.cancelled,
        InviteRefusal.expired,
        InviteRefusal.notAnInvite,
      ]);
    });
  });
}
