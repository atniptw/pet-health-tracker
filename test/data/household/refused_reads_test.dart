import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/household/refused_reads.dart';

void main() {
  FirebaseException failure(String code) =>
      FirebaseException(plugin: 'cloud_firestore', code: code);

  Stream<int?> readsThen(Object error) async* {
    yield 1;
    throw error;
  }

  test('emits null and closes once the rules refuse the read', () {
    expect(
      nullOnceRefused(readsThen(failure('permission-denied'))),
      emitsInOrder([1, null, emitsDone]),
    );
  });

  test('passes any other error through', () {
    expect(
      nullOnceRefused(readsThen(failure('unavailable'))),
      emitsInOrder([1, emitsError(isA<FirebaseException>()), emitsDone]),
    );
  });
}
