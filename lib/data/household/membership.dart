/// Being in a household: the documents that say so (data-model.md).
library;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/household.dart';
import 'paths.dart';

/// Whether [uid], the person signed in, is in the household, read as
/// [options] says.
///
/// The rules let only members read a household's memberships, so a refused
/// read means they are not in it.
Future<bool> isMember(
  FirebaseFirestore firestore,
  String householdId,
  String uid, [
  GetOptions? options,
]) async {
  try {
    return (await firestore.doc('${membersPath(householdId)}/$uid').get(options)).exists;
  } on FirebaseException catch (error) {
    if (error.code == 'permission-denied') return false;
    rethrow;
  }
}

/// Adds to [batch] the writes that put [uid] in the household: their
/// membership, their name in it, and the household in their own list.
/// Someone joining names the invite they used, [inviteId].
void addMembership(
  WriteBatch batch,
  FirebaseFirestore firestore,
  String householdId, {
  required String uid,
  required String displayName,
  required Role role,
  String? inviteId,
}) => batch
  ..set(firestore.doc('${membersPath(householdId)}/$uid'), {
    MemberFields.role: role.name,
    MemberFields.joinedAt: FieldValue.serverTimestamp(),
    MemberFields.inviteId: ?inviteId,
  })
  ..set(firestore.doc('${namesPath(householdId)}/$uid'), {NameFields.displayName: displayName})
  ..update(firestore.doc(personPath(uid)), {
    PersonFields.households: FieldValue.arrayUnion([householdId]),
  });
