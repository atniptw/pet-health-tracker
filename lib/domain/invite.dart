import 'dart:convert';
import 'dart:math';

/// Where an invite is: unused, used once by joining, or cancelled.
enum InviteStatus { pending, used, cancelled }

/// A one-time code an admin or the owner shows to let someone join (FR-004).
class Invite {
  const Invite({
    required this.token,
    required this.householdId,
    required this.expiresAt,
    required this.status,
  });

  final String token;
  final String householdId;

  /// When joining with it stops working, in UTC.
  final DateTime expiresAt;
  final InviteStatus status;

  /// Whether [now] is at or past [expiresAt].
  bool isExpired(DateTime now) => !now.isBefore(expiresAt);

  @override
  bool operator ==(Object other) =>
      other is Invite &&
      other.token == token &&
      other.householdId == householdId &&
      other.expiresAt == expiresAt &&
      other.status == status;

  @override
  int get hashCode => Object.hash(token, householdId, expiresAt, status);
}

/// What an invite's QR code holds: `pht-join:{householdId}:{token}`.
class InviteCode {
  const InviteCode({required this.householdId, required this.token});

  final String householdId;
  final String token;

  static const _scheme = 'pht-join';
  static const _uuid = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
  static const _token = '[A-Za-z0-9_-]{22}';
  static final _pattern = RegExp('^$_scheme:($_uuid):($_token)\$');

  /// The code [text] holds, or null when it isn't an invite code.
  static InviteCode? parse(String text) {
    final match = _pattern.firstMatch(text);
    if (match == null) return null;
    return InviteCode(householdId: match[1]!, token: match[2]!);
  }

  @override
  String toString() => '$_scheme:$householdId:$token';

  @override
  bool operator ==(Object other) =>
      other is InviteCode && other.householdId == householdId && other.token == token;

  @override
  int get hashCode => Object.hash(householdId, token);
}

/// 128 bits from [random], base64url without padding.
String newInviteToken(Random random) {
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  return base64Url.encode(bytes).replaceAll('=', '');
}
