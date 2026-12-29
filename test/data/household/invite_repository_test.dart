// The doubles below stand in for Firestore classes cloud_firestore marks
// @sealed, as fake_cloud_firestore's own do.
// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/household/invite_repository.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/household.dart';
import 'package:pet_health_tracker/domain/invite.dart';

final now = DateTime.utc(2026, 12, 28, 18);

const household = Household(id: 'h1', name: 'Home', ownerId: 'owner');
const code = InviteCode(householdId: 'h1', token: 't1');

typedef _Data = Map<String, dynamic>;

FirebaseException _failure(String code) => FirebaseException(plugin: 'cloud_firestore', code: code);

/// [FakeFirebaseFirestore] whose reads and joins can fail.
class _Firestore extends FakeFirebaseFirestore {
  /// Paths whose listeners, and `get`s from the server, fail, with why. Other
  /// `get`s still work.
  final failing = <String, FirebaseException>{};

  /// Paths whose listeners get the snapshots given here.
  final followed = <String, Stream<DocumentSnapshot<_Data>> Function(bool metadataChanges)>{};

  /// Whether every path fails as those in [failing] do.
  bool offline = false;

  /// Runs in place of committing a batch, whose writes are dropped.
  Future<void> Function()? onCommit;

  /// What each batch writes, by path.
  final batches = <Map<String, Object?>>[];

  @override
  DocumentReference<_Data> doc(String documentPath) {
    final doc = super.doc(documentPath);
    if (followed[documentPath] case final snapshots?) return _FollowedDoc(snapshots);
    final failure = offline ? _failure('unavailable') : failing[documentPath];
    return failure == null ? doc : _FailingDoc(doc, failure);
  }

  @override
  WriteBatch batch() {
    batches.add({});
    return _Batch(super.batch(), batches.last, onCommit);
  }
}

class _FollowedDoc extends Fake implements DocumentReference<_Data> {
  _FollowedDoc(this._snapshots);

  final Stream<DocumentSnapshot<_Data>> Function(bool metadataChanges) _snapshots;

  @override
  Stream<DocumentSnapshot<_Data>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => _snapshots(includeMetadataChanges);
}

class _Snapshot extends Fake implements DocumentSnapshot<_Data> {
  _Snapshot(this._data, {bool pending = false}) : metadata = _Metadata(pending);

  final _Data _data;

  @override
  final SnapshotMetadata metadata;

  @override
  bool get exists => true;

  @override
  _Data data() => _data;
}

class _Metadata extends Fake implements SnapshotMetadata {
  _Metadata(this.hasPendingWrites);

  @override
  final bool hasPendingWrites;
}

class _FailingDoc extends Fake implements DocumentReference<_Data> {
  _FailingDoc(this._doc, this._failure);

  final DocumentReference<_Data> _doc;
  final FirebaseException _failure;

  @override
  String get path => _doc.path;

  @override
  Future<DocumentSnapshot<_Data>> get([GetOptions? options]) =>
      options?.source == Source.server ? Future.error(_failure) : _doc.get();

  @override
  Stream<DocumentSnapshot<_Data>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => Stream.error(_failure);

  @override
  Future<void> set(_Data data, [SetOptions? options]) => _doc.set(data, options);

  @override
  Future<void> update(Map<Object, Object?> data) => _doc.update(data);
}

/// [_batch], adding what it writes to [_writes], and running [_onCommit]
/// if there is one in place of committing it.
class _Batch extends Fake implements WriteBatch {
  _Batch(this._batch, this._writes, this._onCommit);

  final WriteBatch _batch;
  final Map<String, Object?> _writes;
  final Future<void> Function()? _onCommit;

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {
    _writes[document.path] = data;
    _batch.set(document, data, options);
  }

  @override
  void update<T>(DocumentReference<T> document, T data) {
    _writes[document.path] = data;
    _batch.update(document, data);
  }

  @override
  Future<void> commit() => (_onCommit ?? _batch.commit)();
}

void main() {
  late _Firestore firestore;
  late DateTime clock;
  late InviteRepository repo;

  setUp(() async {
    firestore = _Firestore();
    clock = now;
    final auth = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1'));
    repo = FirestoreInviteRepository(auth, firestore, () => clock);
    await firestore.doc('people/u1').set({
      'displayName': 'Sam',
      'households': ['own'],
    });
    await firestore.doc('households/h1').set({'name': 'Home', 'ownerId': 'owner'});
  });

  Future<_Data?> doc(String path) async => (await firestore.doc(path).get()).data();

  Future<void> addInvite({String status = 'pending'}) => firestore
      .doc('households/h1/invites/t1')
      .set({'createdBy': 'owner', 'createdAt': Timestamp.fromDate(now), 'status': status});

  Future<void> setStatus(String status) =>
      firestore.doc('households/h1/invites/t1').update({'status': status});

  Invite invite({InviteStatus status = InviteStatus.pending}) => Invite(
    token: 't1',
    householdId: 'h1',
    expiresAt: now.add(const Duration(minutes: 15)),
    status: status,
  );

  Matcher refusedAs(InviteRefusal reason) =>
      throwsA(isA<InviteRefused>().having((refused) => refused.reason, 'reason', reason));

  /// Sets the phone's clock a day ahead of the server's.
  void runClockFast() => clock = DateTime.now().add(const Duration(days: 1));

  /// Matches a [Timestamp] the server gave just now.
  final serverNow = isA<Timestamp>().having(
    (at) => at.toDate().difference(DateTime.now()).abs(),
    'time since',
    lessThan(const Duration(minutes: 1)),
  );

  group('create', () {
    test('002-US2-S1: makes a pending invite that expires 15 minutes after the '
        "server's time", () async {
      runClockFast();

      final made = await repo.create('h1');

      final stored = (await doc('households/h1/invites/${made.token}'))!;
      expect(stored, {'createdBy': 'u1', 'createdAt': serverNow, 'status': 'pending'});
      final createdAt = (stored['createdAt'] as Timestamp).toDate();
      expect(made.expiresAt.isAtSameMomentAs(createdAt.add(const Duration(minutes: 15))), isTrue);
      expect(made.expiresAt.isUtc, isTrue);
      expect(made.householdId, 'h1');
      expect(made.status, InviteStatus.pending);
    });

    test('fails offline, making no invite for later', () async {
      firestore.offline = true;

      await expectLater(repo.create('h1'), throwsA(isA<FirebaseException>()));

      firestore.offline = false;
      expect((await firestore.collection('households/h1/invites').get()).docs, isEmpty);
    });

    test('002-FR-004: gives each invite a token of its own, 128 bits long', () async {
      final tokens = {for (var i = 0; i < 5; i++) (await repo.create('h1')).token};

      expect(tokens, hasLength(5));
      expect(tokens, everyElement(matches(RegExp(r'^[A-Za-z0-9_-]{22}$'))));
    });
  });

  group('watch', () {
    /// What `watch` has emitted, as it grows.
    List<Invite> follow() {
      final seen = <Invite>[];
      final subscription = repo.watch(invite()).listen(seen.add);
      addTearDown(() => unawaited(subscription.cancel()));
      return seen;
    }

    for (final status in [InviteStatus.used, InviteStatus.cancelled]) {
      test('002-FR-004: follows the invite until it is ${status.name}', () async {
        await addInvite();
        final seen = follow();
        await pumpEventQueue();

        await setStatus(status.name);
        await pumpEventQueue();

        expect(seen, [invite(), invite(status: status)]);
      });
    }

    test('002-FR-004: is cancelled only once the server has it', () async {
      const cancelled = {'status': 'cancelled'};
      final snapshots = StreamController<DocumentSnapshot<_Data>>();
      addTearDown(snapshots.close);
      late bool followsMetadata;
      firestore.followed['households/h1/invites/t1'] = (metadataChanges) {
        followsMetadata = metadataChanges;
        return snapshots.stream;
      };
      final seen = follow();

      snapshots
        ..add(_Snapshot(const {'status': 'pending'}))
        ..add(_Snapshot(cancelled, pending: true));
      await pumpEventQueue();
      expect(seen, [invite()]);

      // Firestore reports the write reaching the server as a metadata change.
      expect(followsMetadata, isTrue);
      snapshots.add(_Snapshot(cancelled));
      await pumpEventQueue();
      expect(seen, [invite(), invite(status: InviteStatus.cancelled)]);
    });

    test('gives an invite deleted with its household as cancelled', () async {
      await addInvite();
      final seen = follow();
      await pumpEventQueue();

      await firestore.doc('households/h1/invites/t1').delete();
      await pumpEventQueue();

      expect(seen.last, invite(status: InviteStatus.cancelled));
    });

    testWidgets('002-FR-004: emits the invite again once it expires', (tester) async {
      await addInvite();
      clock = now.add(const Duration(minutes: 5));
      final seen = follow();
      await tester.pump(const Duration(minutes: 9, seconds: 59));
      expect(seen, [invite()]);

      await tester.pump(const Duration(seconds: 1));

      expect(seen, [invite(), invite()]);
    });

    testWidgets('an invite cancelled before it expires stays cancelled', (tester) async {
      await addInvite();
      final seen = follow();
      await tester.pump();
      await setStatus('cancelled');
      await tester.pump();

      await tester.pump(const Duration(minutes: 15));

      expect(seen.last, invite(status: InviteStatus.cancelled));
    });

    testWidgets('stops waiting for the invite to expire once no longer listened to', (
      tester,
    ) async {
      await addInvite();
      final subscription = repo.watch(invite()).listen((_) {});
      await tester.pump();

      // The test fails if a timer is still pending when it ends.
      unawaited(subscription.cancel());
    });

    test('passes on a failed read', () {
      firestore.failing['households/h1/invites/t1'] = _failure('unavailable');

      expect(repo.watch(invite()), emitsError(isA<FirebaseException>()));
    });
  });

  test('002-FR-004: cancel cancels the invite, changing nothing else', () async {
    await addInvite();

    await repo.cancel(invite());

    expect(await doc('households/h1/invites/t1'), {
      'createdBy': 'owner',
      'createdAt': Timestamp.fromDate(now),
      'status': 'cancelled',
    });
  });

  group('join', () {
    /// Has the rules refuse the next join, after [change].
    void refuseJoin([Future<void> Function()? change]) {
      firestore.onCommit = () async {
        await change?.call();
        throw _failure('permission-denied');
      };
    }

    test('002-US2-S1: makes the person a member and returns the household', () async {
      await addInvite();

      expect(await repo.join(code), household);

      expect(await doc('households/h1/members/u1'), {
        'role': 'member',
        'joinedAt': isA<Timestamp>(),
        'inviteId': 't1',
      });
      expect(await doc('households/h1/names/u1'), {'displayName': 'Sam'});
      expect(await doc('people/u1'), {
        'displayName': 'Sam',
        'households': ['own', 'h1'],
      });
    });

    test('joins in one batch, which the rules check as a whole', () async {
      await addInvite();

      await repo.join(code);

      expect(firestore.batches.single.keys, {
        'households/h1/invites/t1',
        'households/h1/members/u1',
        'households/h1/names/u1',
        'people/u1',
      });
    });

    test("asks for the server's time as when the person joined", () async {
      await addInvite();

      await repo.join(code);

      final membership = firestore.batches.single['households/h1/members/u1']! as _Data;
      expect(membership['joinedAt'], isA<FieldValue>());
    });

    test('002-FR-004: marks the invite used by the person', () async {
      await addInvite();

      await repo.join(code);

      expect(await doc('households/h1/invites/t1'), {
        'createdBy': 'owner',
        'createdAt': Timestamp.fromDate(now),
        'status': 'used',
        'usedBy': 'u1',
      });
    });

    test('joins when the rules refuse someone not a member their membership', () async {
      await addInvite();
      firestore.failing['households/h1/members/u1'] = _failure('permission-denied');

      expect(await repo.join(code), household);

      firestore.failing.clear();
      expect((await doc('households/h1/members/u1'))?['role'], 'member');
    });

    for (final (status, reason) in [
      ('used', InviteRefusal.used),
      ('cancelled', InviteRefusal.cancelled),
    ]) {
      test('002-US2-S3: refuses a $status invite, saying so', () async {
        await addInvite(status: status);

        await expectLater(repo.join(code), refusedAs(reason));

        expect(await doc('households/h1/members/u1'), isNull);
      });

      test('002-US2-S3: says an invite $status while joining was $status', () async {
        await addInvite();
        refuseJoin(() => setStatus(status));

        await expectLater(repo.join(code), refusedAs(reason));
      });
    }

    test('002-US2-S3: says a pending invite the rules refuse has expired', () async {
      await addInvite();
      refuseJoin();

      await expectLater(repo.join(code), refusedAs(InviteRefusal.expired));

      expect(await doc('households/h1/members/u1'), isNull);
      expect(await doc('households/h1/names/u1'), isNull);
      expect((await doc('people/u1'))?['households'], ['own']);
    });

    test('002-US2-S3: refuses a code whose invite does not exist', () async {
      await expectLater(repo.join(code), refusedAs(InviteRefusal.notAnInvite));
    });

    for (final status in InviteStatus.values) {
      test('returns the household of someone already in it, leaving its ${status.name} invite as '
          'it is', () async {
        await addInvite(status: status.name);
        await firestore.doc('households/h1/members/u1').set({'role': 'admin'});

        expect(await repo.join(code), household);

        expect((await doc('households/h1/invites/t1'))?['status'], status.name);
        expect(await doc('households/h1/members/u1'), {'role': 'admin'});
      });
    }

    for (final path in ['households/h1/members/u1', 'households/h1/invites/t1', 'people/u1']) {
      test('fails offline, joining nothing, when only the cache has $path', () async {
        await addInvite();
        firestore.failing[path] = _failure('unavailable');

        await expectLater(repo.join(code), throwsA(isA<FirebaseException>()));

        expect(firestore.batches, isEmpty);
      });
    }

    test('reads the household joined from the server', () async {
      await addInvite();
      firestore.failing['households/h1'] = _failure('unavailable');

      await expectLater(repo.join(code), throwsA(isA<FirebaseException>()));
    });

    test('passes on a join that fails for another reason than the rules', () async {
      await addInvite();
      firestore.onCommit = () => Future.error(_failure('unavailable'));

      await expectLater(
        repo.join(code),
        throwsA(isA<FirebaseException>().having((error) => error.code, 'code', 'unavailable')),
      );
    });
  });
}
