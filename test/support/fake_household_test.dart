import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a FakeFirebaseFirestore write is seen by a snapshot listener', () async {
    final firestore = FakeFirebaseFirestore();
    final pets = firestore.collection('households').doc('h1').collection('pets');
    final names = pets.snapshots().map((s) => s.docs.map((d) => d['name']).toList());
    final seen = expectLater(names, emitsThrough(['Rex']));

    await pets.doc('p1').set({'name': 'Rex'});

    await seen;
  });

  test('a MockFirebaseAuth signed in as a given uid reports it', () async {
    final auth = MockFirebaseAuth(
      signedIn: true,
      mockUser: MockUser(uid: 'person-1', displayName: 'Sam'),
    );

    expect(auth.currentUser?.uid, 'person-1');
    expect(
      await auth.authStateChanges().first,
      isA<MockUser>().having((u) => u.uid, 'uid', 'person-1'),
    );
  });
}
