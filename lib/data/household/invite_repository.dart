import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../domain/household.dart';
import '../../domain/invite.dart';
import '../repositories.dart';
import 'documents.dart';
import 'membership.dart';
import 'paths.dart';

/// How long an invite can be used, as `firestore.rules` has it.
const _validFor = Duration(minutes: 15);

const _fromServer = GetOptions(source: Source.server);

/// [InviteRepository] on Firestore, for the person signed in to Firebase
/// Auth. Its actions wait for the server (research §11).
class FirestoreInviteRepository implements InviteRepository {
  FirestoreInviteRepository(this._auth, this._firestore, this._clock);

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final Clock _clock;

  @override
  Future<Invite> create(String householdId) async {
    // Read from the server, so a phone that is offline fails here rather
    // than making the invite once it is back online.
    await _firestore.doc(householdPath(householdId)).get(_fromServer);
    final token = newInviteToken(Random.secure());
    final doc = _inviteDoc(householdId, token);
    await doc.set({
      InviteFields.createdBy: _auth.currentUser!.uid,
      InviteFields.createdAt: FieldValue.serverTimestamp(),
      InviteFields.status: InviteStatus.pending.name,
    });
    final createdAt = (await doc.get(_fromServer)).data()![InviteFields.createdAt]! as Timestamp;
    return Invite(
      token: token,
      householdId: householdId,
      expiresAt: createdAt.toDate().toUtc().add(_validFor),
      status: InviteStatus.pending,
    );
  }

  /// Emits the invite again when it expires, since its document doesn't
  /// change then. A cancel counts once the server has it, and an invite
  /// deleted with its household counts as cancelled.
  @override
  Stream<Invite> watch(Invite invite) => Stream.multi((out) {
    var latest = invite;
    final expiry = Timer(invite.expiresAt.difference(_clock()), () => out.add(latest));
    final snapshots = _inviteDoc(
      invite.householdId,
      invite.token,
    ).snapshots(includeMetadataChanges: true);
    final changes = snapshots.where((doc) => !doc.metadata.hasPendingWrites).listen((doc) {
      latest = Invite(
        token: invite.token,
        householdId: invite.householdId,
        expiresAt: invite.expiresAt,
        status: _status(doc) ?? InviteStatus.cancelled,
      );
      out.add(latest);
    }, onError: out.addError);
    out.onCancel = () {
      expiry.cancel();
      return changes.cancel();
    };
  });

  @override
  Future<void> cancel(Invite invite) => _inviteDoc(
    invite.householdId,
    invite.token,
  ).update({InviteFields.status: InviteStatus.cancelled.name});

  @override
  Future<Household> join(InviteCode code) async {
    final uid = _auth.currentUser!.uid;
    if (!await isMember(_firestore, code.householdId, uid, _fromServer)) await _use(code, uid);
    final household = await _firestore.doc(householdPath(code.householdId)).get(_fromServer);
    return householdFromDoc(household);
  }

  /// Makes [uid] a member with the invite [code] names. The rules say
  /// whether it has expired, by the server's time.
  Future<void> _use(InviteCode code, String uid) async {
    final InviteCode(:householdId, :token) = code;
    final invite = _inviteDoc(householdId, token);
    await _refuseUnlessPending(invite);
    final person = await _firestore.doc(personPath(uid)).get(_fromServer);
    final batch = _firestore.batch()
      ..update(invite, {InviteFields.status: InviteStatus.used.name, InviteFields.usedBy: uid});
    addMembership(
      batch,
      _firestore,
      householdId,
      uid: uid,
      displayName: person.data()![PersonFields.displayName]! as String,
      role: Role.member,
      inviteId: token,
    );
    try {
      await batch.commit();
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied') rethrow;
      // Someone else may have used or cancelled it meanwhile.
      await _refuseUnlessPending(invite);
      throw const InviteRefused(InviteRefusal.expired);
    }
  }

  Future<void> _refuseUnlessPending(DocumentReference<Map<String, Object?>> invite) async {
    final refusal = switch (_status(await invite.get(_fromServer))) {
      InviteStatus.pending => null,
      InviteStatus.used => InviteRefusal.used,
      InviteStatus.cancelled => InviteRefusal.cancelled,
      null => InviteRefusal.notAnInvite,
    };
    if (refusal != null) throw InviteRefused(refusal);
  }

  DocumentReference<Map<String, Object?>> _inviteDoc(String householdId, String token) =>
      _firestore.doc('${invitesPath(householdId)}/$token');

  /// Null when [doc] doesn't exist.
  static InviteStatus? _status(DocumentSnapshot<Map<String, Object?>> doc) =>
      doc.exists ? InviteStatus.values.byName(doc.data()![InviteFields.status]! as String) : null;
}
