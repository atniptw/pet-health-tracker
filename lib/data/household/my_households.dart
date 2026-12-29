import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../domain/household.dart';
import '../../domain/names.dart';
import 'documents.dart';
import 'paths.dart';
import 'refused_reads.dart';

/// The household, or null once it is deleted or the person is no longer a
/// member, when the rules refuse reading it.
Stream<Household?> watchHousehold(FirebaseFirestore firestore, String householdId) =>
    nullOnceRefused(
      firestore
          .doc(householdPath(householdId))
          .snapshots()
          .map((doc) => doc.exists ? householdFromDoc(doc) : null),
    );

/// The households listed in [person], a person's document with its metadata
/// changes, that [watch] can still read, by name. Emits once every listed
/// household has been read.
Stream<List<Household>> watchMyHouseholds(
  Stream<DocumentSnapshot<Map<String, Object?>>> person,
  Stream<Household?> Function(String householdId) watch,
) => Stream<List<Household>>.multi((out) {
  final following = <String, StreamSubscription<Household?>>{};
  final read = <String, Household?>{};
  var listed = const <String>[];

  void emit() {
    if (listed.every(read.containsKey)) out.add(read.values.nonNulls.toList()..sort(_byName));
  }

  void follow(String id) {
    following[id] = watch(id).listen(
      (household) {
        read[id] = household;
        emit();
      },
      onError: out.addError,
      onDone: () => following.remove(id),
    );
  }

  final people = person.where(_settled).listen((doc) {
    listed = ((doc.data()?[PersonFields.households] ?? const <String>[]) as List).cast();
    // Joining a household again writes the list without changing it, so this
    // also follows again one that stopped being readable.
    listed.where((id) => !following.containsKey(id)).toList().forEach(follow);
    emit();
  }, onError: out.addError);
  out.onCancel = () async {
    await people.cancel();
    await Future.wait([for (final each in following.values.toList()) each.cancel()]);
  };
}).distinct(listEquals);

final _byName = byName<Household>(name: (home) => home.name, id: (home) => home.id);

/// Whether the rules can already let the person read what [doc] lists: not
/// while the write adding a household is on its way to the server. Offline,
/// [doc] is used as the phone has it.
bool _settled(DocumentSnapshot<Object?> doc) =>
    !doc.metadata.hasPendingWrites || doc.metadata.isFromCache;
