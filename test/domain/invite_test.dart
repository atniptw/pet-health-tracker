import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/domain/invite.dart';

void main() {
  const householdId = '3f2b8c1e-9a4d-4e7b-8c6f-1d2e3f4a5b6c';
  const token = 'AAECAwQFBgcICQoLDA0ODw';
  final expiresAt = DateTime.utc(2026, 11, 29, 18, 15);

  Invite invite({InviteStatus status = InviteStatus.pending}) =>
      Invite(token: token, householdId: householdId, expiresAt: expiresAt, status: status);

  group('Invite', () {
    test('invites with the same fields are equal', () {
      expect(invite(), invite());
      expect(invite().hashCode, invite().hashCode);
    });

    test('invites differing in any field are not equal', () {
      expect(
        invite(),
        isNot(
          Invite(
            token: 'other',
            householdId: householdId,
            expiresAt: expiresAt,
            status: InviteStatus.pending,
          ),
        ),
      );
      expect(
        invite(),
        isNot(
          Invite(
            token: token,
            householdId: 'other',
            expiresAt: expiresAt,
            status: InviteStatus.pending,
          ),
        ),
      );
      expect(
        invite(),
        isNot(
          Invite(
            token: token,
            householdId: householdId,
            expiresAt: expiresAt.add(const Duration(seconds: 1)),
            status: InviteStatus.pending,
          ),
        ),
      );
      expect(invite(), isNot(invite(status: InviteStatus.used)));
    });

    test('002-FR-004: an invite is pending, used or cancelled', () {
      expect(InviteStatus.values, [
        InviteStatus.pending,
        InviteStatus.used,
        InviteStatus.cancelled,
      ]);
    });

    test('002-FR-004: an unused invite expires at its expiry time', () {
      expect(invite().isExpired(expiresAt.subtract(const Duration(seconds: 1))), isFalse);
      expect(invite().isExpired(expiresAt), isTrue);
      expect(invite().isExpired(expiresAt.add(const Duration(minutes: 1))), isTrue);
    });
  });

  group('InviteCode', () {
    const code = InviteCode(householdId: householdId, token: token);

    test('002-FR-004: a code is written as pht-join:{householdId}:{token}', () {
      expect(code.toString(), 'pht-join:$householdId:$token');
    });

    test('002-FR-004: a written code parses back to the same code', () {
      expect(InviteCode.parse(code.toString()), code);
    });

    test('002-FR-004: a token may hold base64url\'s - and _', () {
      expect(
        InviteCode.parse('pht-join:$householdId:-_ECAwQFBgcICQoLDA0ODw'),
        const InviteCode(householdId: householdId, token: '-_ECAwQFBgcICQoLDA0ODw'),
      );
    });

    test('codes with the same fields are equal', () {
      expect(code, const InviteCode(householdId: householdId, token: token));
      expect(code.hashCode, const InviteCode(householdId: householdId, token: token).hashCode);
      expect(
        code,
        isNot(const InviteCode(householdId: householdId, token: 'BBECAwQFBgcICQoLDA0ODw')),
      );
      expect(
        code,
        isNot(const InviteCode(householdId: '00000000-0000-4000-8000-000000000000', token: token)),
      );
    });

    test('002-FR-004: anything that is not an invite code parses to null', () {
      for (final text in [
        '',
        'hello',
        'https://example.com/$householdId/$token',
        'pht-join:',
        'pht-join:$householdId',
        'pht-join:$householdId:',
        'pht-join::$token',
        'PHT-JOIN:$householdId:$token',
        ' pht-join:$householdId:$token',
        'pht-join:$householdId:$token ',
        'pht-join:$householdId:$token:extra',
        'pht-join:not-a-uuid:$token',
        'pht-join:3f2b8c1e9a4d4e7b8c6f1d2e3f4a5b6c:$token',
        'pht-join:3f2b8c1-9a4d-4e7b-8c6f-1d2e3f4a5b6c0:$token',
        'pht-join:${householdId.toUpperCase()}:$token',
        'pht-join:$householdId/invites/x:$token',
        'pht-join:$householdId:${token}A',
        'pht-join:$householdId:${token.substring(1)}',
        'pht-join:$householdId:AAECAwQFBgcICQoLDA0OD/',
        'pht-join:$householdId:AAECAwQFBgcICQoLDA0OD=',
      ]) {
        expect(InviteCode.parse(text), isNull, reason: text);
      }
    });
  });

  group('newInviteToken', () {
    test('002-FR-004: a token is 128 random bits, base64url without padding', () {
      final made = newInviteToken(Random(1));
      expect(made, matches(RegExp(r'^[A-Za-z0-9_-]{22}$')));
      expect(base64Url.decode('$made=='), hasLength(16));
    });

    test('a token uses the base64url alphabet, with the padding dropped', () {
      expect(newInviteToken(_AllOnes()), '${'_' * 21}w');
    });

    test('tokens come from the random source passed in', () {
      expect(newInviteToken(Random(1)), newInviteToken(Random(1)));
      expect(newInviteToken(Random(1)), isNot(newInviteToken(Random(2))));
    });

    test('a token parses inside a code', () {
      final made = newInviteToken(Random(3));
      expect(
        InviteCode.parse('pht-join:$householdId:$made'),
        InviteCode(householdId: householdId, token: made),
      );
    });
  });
}

/// A random source whose every byte is 0xFF.
class _AllOnes implements Random {
  @override
  int nextInt(int max) => max - 1;

  @override
  bool nextBool() => true;

  @override
  double nextDouble() => 1;
}
