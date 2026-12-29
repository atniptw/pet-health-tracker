import '../domain/household.dart';

/// Signing in needs a connection, and there is none.
class NotOnline implements Exception {}

/// The caller owns [households], so must hand them over or delete them
/// first (FR-014).
class StillOwner implements Exception {
  const StillOwner(this.households);

  final List<Household> households;
}

/// Why `InviteRepository.join` refused a code.
enum InviteRefusal { used, cancelled, expired, notAnInvite }

class InviteRefused implements Exception {
  const InviteRefused(this.reason);

  final InviteRefusal reason;
}

/// The phone's records are already moving into another household, or for
/// someone else, so they can't be moved as asked (research §4).
class AlreadyMoving implements Exception {
  const AlreadyMoving(
    this.householdId, {
    required this.householdName,
    required this.done,
    required this.tryAgain,
  });

  /// The household they are moving into.
  final String householdId;

  /// Null when the person can't read that household.
  final String? householdName;

  /// Ends as that move does.
  final Future<void> done;

  /// Runs that move again once it has failed, as it was asked for.
  final Future<void> Function(void Function() onProgress) tryAgain;
}
