import 'names.dart';

/// Someone signed in, with the name other members see (FR-012).
class Person {
  const Person({required this.uid, required this.displayName});

  /// The Firebase Auth user id.
  final String uid;
  final String displayName;

  @override
  bool operator ==(Object other) =>
      other is Person && other.uid == uid && other.displayName == displayName;

  @override
  int get hashCode => Object.hash(uid, displayName);
}

/// [name] trimmed; throws [ArgumentError] unless it is 1–40 characters.
String validDisplayName(String name) => checkedNameLength(name.trim());

/// The name a first sign-in starts with: the account's [name] trimmed and
/// cut by [cutToNameLimits], or "Me" when the account has none
/// (data-model.md).
String accountDisplayName(String? name) {
  final kept = cutToNameLimits((name ?? '').trim()).trimRight();
  return kept.isEmpty ? 'Me' : kept;
}
