// The double below stands in for a Firestore class cloud_firestore marks
// @sealed, as fake_cloud_firestore's own do.
// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/household/my_households.dart';
import 'package:pet_health_tracker/domain/household.dart';

/// A person's document listing [households]; null when there is none.
class _PersonDoc extends Fake implements DocumentSnapshot<Map<String, Object?>> {
  _PersonDoc(this.households, {bool pending = false, bool fromCache = false})
    : metadata = _Metadata(pending, fromCache);

  final List<String>? households;

  @override
  final SnapshotMetadata metadata;

  @override
  Map<String, Object?>? data() => households == null ? null : {'households': households};
}

class _Metadata extends Fake implements SnapshotMetadata {
  _Metadata(this.hasPendingWrites, this.isFromCache);

  @override
  final bool hasPendingWrites;

  @override
  final bool isFromCache;
}

Household named(String name, {String? id}) =>
    Household(id: id ?? name.toLowerCase(), name: name, ownerId: 'u1');

void main() {
  late StreamController<DocumentSnapshot<Map<String, Object?>>> person;

  /// Each time a household was watched, in order.
  late List<(String, StreamController<Household?>)> watched;
  late List<List<String>> seen;
  late List<Object> errors;
  late StreamSubscription<List<Household>> subscription;

  setUp(() {
    person = StreamController();
    addTearDown(person.close);
    watched = [];
    seen = [];
    errors = [];
    subscription =
        watchMyHouseholds(person.stream, (id) {
          final reads = StreamController<Household?>();
          addTearDown(reads.close);
          watched.add((id, reads));
          return reads.stream;
        }).listen(
          (households) => seen.add([for (final household in households) household.name]),
          onError: errors.add,
        );
  });

  tearDown(() => subscription.cancel());

  List<String> watchedIds() => [for (final (id, _) in watched) id];

  Future<void> list(List<String>? ids, {bool pending = false, bool fromCache = false}) async {
    person.add(_PersonDoc(ids, pending: pending, fromCache: fromCache));
    await pumpEventQueue();
  }

  Future<void> answer(int index, Household? household) async {
    watched[index].$2.add(household);
    await pumpEventQueue();
  }

  /// The rules refuse the read: null, then done (refused_reads.dart).
  Future<void> refuse(int index) async {
    await answer(index, null);
    await watched[index].$2.close();
    await pumpEventQueue();
  }

  test('emits the households by name once each has been read', () async {
    await list(['mum', 'home']);
    await answer(0, named('Mum'));
    expect(seen, isEmpty);

    await answer(1, named('home'));

    expect(seen, [
      ['home', 'Mum'],
    ]);
  });

  test('emits none for a person in no household, or with no document yet', () async {
    await list(null);
    expect(seen, [<String>[]]);

    await list([]);
    expect(seen, [<String>[]]);
  });

  test('follows a household joined later, and a rename', () async {
    await list(['home']);
    await answer(0, named('Home'));
    await list(['home', 'mum']);
    await answer(1, named('Mum'));
    await answer(0, named('Our place', id: 'home'));

    expect(watchedIds(), ['home', 'mum']);
    expect(seen, [
      ['Home'],
      ['Home', 'Mum'],
      ['Mum', 'Our place'],
    ]);
  });

  test("leaves out a household the person can't read any more", () async {
    await list(['home', 'mum']);
    await answer(0, named('Home'));
    await answer(1, named('Mum'));

    await refuse(1);

    expect(seen.last, ['Home']);
  });

  test('follows again a household the person was invited back to', () async {
    await list(['home']);
    await refuse(0);
    expect(seen, [<String>[]]);

    await list(['home']);
    await answer(1, named('Home'));

    expect(seen.last, ['Home']);
  });

  test(
    "waits until the server has the write adding a household, which the rules can't show before",
    () async {
      await list(['home'], pending: true);
      expect(watched, isEmpty);

      await list(['home']);
      expect(watchedIds(), ['home']);
    },
  );

  test('uses the list on the phone while offline, even with a write waiting', () async {
    await list(['home'], pending: true, fromCache: true);
    await answer(0, named('Home'));

    expect(seen, [
      ['Home'],
    ]);
  });

  test("passes on a failed read of the person's list or of a household", () async {
    await list(['home']);
    watched.single.$2.addError('household');
    person.addError('person');
    await pumpEventQueue();

    expect(errors, ['household', 'person']);
  });

  test('stops following everything once cancelled', () async {
    await list(['home']);

    await subscription.cancel();

    expect(person.hasListener, isFalse);
    expect(watched.single.$2.hasListener, isFalse);
  });
}
