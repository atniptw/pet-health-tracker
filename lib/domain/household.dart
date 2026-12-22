import 'names.dart';

/// A group of people who share pets and their events.
class Household {
  const Household({required this.id, required this.name, required this.ownerId});

  final String id;
  final String name;

  /// The uid of the household's one owner (FR-014).
  final String ownerId;

  @override
  bool operator ==(Object other) =>
      other is Household && other.id == id && other.name == name && other.ownerId == ownerId;

  @override
  int get hashCode => Object.hash(id, name, ownerId);
}

/// A member's permission level, and what it allows (FR-009).
enum Role {
  owner,
  admin,
  member;

  bool get canInvite => this != member;
  bool get canCancelInvites => this != member;
  bool get canRename => this != member;

  /// Admins remove only Members; the owner removes anyone but themself.
  bool canRemove(Role target) => switch (this) {
    owner => target != owner,
    admin => target == member,
    member => false,
  };

  bool get canChangeLevels => this == owner;
  bool get canHandOver => this == owner;
  bool get canDeleteHousehold => this == owner;

  /// The owner can't leave until they hand over or delete the household (FR-014).
  bool get canLeave => this != owner;
}

/// A person's level in one household.
class Membership {
  const Membership({required this.uid, required this.role});

  final String uid;
  final Role role;

  @override
  bool operator ==(Object other) => other is Membership && other.uid == uid && other.role == role;

  @override
  int get hashCode => Object.hash(uid, role);
}

/// A membership with the member's name, as the members list shows it.
class Member {
  const Member({required this.uid, required this.displayName, required this.role});

  final String uid;
  final String displayName;
  final Role role;

  @override
  bool operator ==(Object other) =>
      other is Member && other.uid == uid && other.displayName == displayName && other.role == role;

  @override
  int get hashCode => Object.hash(uid, displayName, role);
}

/// "{displayName}'s household", cut by [cutToNameLimits] and trimmed, so the
/// rules accept it (research §7).
String defaultHouseholdName(String displayName) =>
    cutToNameLimits("$displayName's household").trim();

/// [name] trimmed; throws [ArgumentError] unless it is 1–40 characters.
String validHouseholdName(String name) => checkedNameLength(name.trim());
