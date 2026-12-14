import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/domain/household.dart';

void main() {
  group('Household', () {
    const home = Household(id: 'h1', name: "Sam's household", ownerId: 'u1');

    test('households with the same fields are equal', () {
      expect(home, Household(id: home.id, name: home.name, ownerId: home.ownerId));
      expect(
        home.hashCode,
        Household(id: home.id, name: home.name, ownerId: home.ownerId).hashCode,
      );
    });

    test('households differing in any field are not equal', () {
      expect(home, isNot(const Household(id: 'h2', name: "Sam's household", ownerId: 'u1')));
      expect(home, isNot(const Household(id: 'h1', name: 'Home', ownerId: 'u1')));
      expect(home, isNot(const Household(id: 'h1', name: "Sam's household", ownerId: 'u2')));
    });
  });

  group('Membership', () {
    const membership = Membership(uid: 'u1', role: Role.admin);

    test('memberships with the same fields are equal', () {
      expect(membership, Membership(uid: membership.uid, role: membership.role));
      expect(membership.hashCode, Membership(uid: membership.uid, role: membership.role).hashCode);
    });

    test('memberships differing in any field are not equal', () {
      expect(membership, isNot(const Membership(uid: 'u2', role: Role.admin)));
      expect(membership, isNot(const Membership(uid: 'u1', role: Role.member)));
    });
  });

  group('Member', () {
    const member = Member(uid: 'u1', displayName: 'Sam', role: Role.owner);

    test('members with the same fields are equal', () {
      expect(member, Member(uid: member.uid, displayName: member.displayName, role: member.role));
      expect(
        member.hashCode,
        Member(uid: member.uid, displayName: member.displayName, role: member.role).hashCode,
      );
    });

    test('members differing in any field are not equal', () {
      expect(member, isNot(const Member(uid: 'u2', displayName: 'Sam', role: Role.owner)));
      expect(member, isNot(const Member(uid: 'u1', displayName: 'Alex', role: Role.owner)));
      expect(member, isNot(const Member(uid: 'u1', displayName: 'Sam', role: Role.admin)));
    });
  });

  group('Role', () {
    test('002-FR-009: the levels are Owner, Admin and Member', () {
      expect(Role.values, [Role.owner, Role.admin, Role.member]);
    });

    test('002-FR-009: a Member may not invite, cancel invites, rename or remove anyone', () {
      expect(Role.member.canInvite, isFalse);
      expect(Role.member.canCancelInvites, isFalse);
      expect(Role.member.canRename, isFalse);
      for (final target in Role.values) {
        expect(Role.member.canRemove(target), isFalse, reason: '$target');
      }
    });

    test('002-FR-009: an Admin may invite, cancel invites, rename and remove only Members', () {
      expect(Role.admin.canInvite, isTrue);
      expect(Role.admin.canCancelInvites, isTrue);
      expect(Role.admin.canRename, isTrue);
      expect(Role.admin.canRemove(Role.member), isTrue);
      expect(Role.admin.canRemove(Role.admin), isFalse);
      expect(Role.admin.canRemove(Role.owner), isFalse);
    });

    test('002-FR-009: the Owner may do what an Admin may, and remove Admins', () {
      expect(Role.owner.canInvite, isTrue);
      expect(Role.owner.canCancelInvites, isTrue);
      expect(Role.owner.canRename, isTrue);
      expect(Role.owner.canRemove(Role.member), isTrue);
      expect(Role.owner.canRemove(Role.admin), isTrue);
    });

    test('002-FR-009: only the Owner may change levels, hand over and delete the household', () {
      expect(Role.owner.canChangeLevels, isTrue);
      expect(Role.owner.canHandOver, isTrue);
      expect(Role.owner.canDeleteHousehold, isTrue);
      for (final role in [Role.admin, Role.member]) {
        expect(role.canChangeLevels, isFalse, reason: '$role');
        expect(role.canHandOver, isFalse, reason: '$role');
        expect(role.canDeleteHousehold, isFalse, reason: '$role');
      }
    });

    test("002-FR-014: the Owner can't leave or remove themself; Admins and Members can leave", () {
      expect(Role.owner.canLeave, isFalse);
      expect(Role.owner.canRemove(Role.owner), isFalse);
      expect(Role.admin.canLeave, isTrue);
      expect(Role.member.canLeave, isTrue);
    });
  });

  group('defaultHouseholdName', () {
    test("a new household is named after its owner, \"{name}'s household\"", () {
      expect(defaultHouseholdName('Sam'), "Sam's household");
    });

    test('a name too long for it is cut to 40 characters', () {
      expect(defaultHouseholdName('a' * 28), "${'a' * 28}'s household");
      expect(defaultHouseholdName('a' * 29), "${'a' * 29}'s househol");
      expect(defaultHouseholdName('🐶' * 30), "${'🐶' * 30}'s househo");
      expect(defaultHouseholdName('👍🏽' * 30), "${'👍🏽' * 30}'s househo");
      expect(defaultHouseholdName('a' * 40), 'a' * 40);
    });

    test('a cut that ends in a space is trimmed', () {
      expect(defaultHouseholdName('a' * 37), "${'a' * 37}'s");
    });

    test('a name over 400 UTF-16 code units is cut at a whole character', () {
      // One user-perceived character of 11 UTF-16 code units.
      const family = '👨‍👩‍👧‍👦';
      expect(defaultHouseholdName('${family * 36}🐶🐶'), '${family * 36}🐶🐶');
      expect(defaultHouseholdName('${family * 36}a'), "${family * 36}a's");
    });
  });
}
