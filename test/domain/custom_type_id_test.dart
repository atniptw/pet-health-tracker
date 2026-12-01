import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/domain/custom_type_id.dart';
import 'package:pet_health_tracker/domain/event_type.dart';

void main() {
  test('is c_ and the unpadded base64url of the match key\'s SHA-256', () {
    // printf 'flea treatment' | openssl dgst -sha256 -binary | base64 | tr '+/' '-_' | tr -d '='
    expect(customTypeId('flea treatment'), 'c_lB6xzLg9x-TfVn1-LQlE4mHHIMbmabrqz-BOLP-ObQ4');
  });

  test('the same match key gives the same id', () {
    expect(customTypeId(matchKey('  Flea   Treatment ')), customTypeId(matchKey('flea treatment')));
  });

  test('different match keys give different ids', () {
    final keys = [
      'flea treatment',
      'flea treatments',
      'Flea treatment',
      'ab',
      'a?',
      'a>',
      'é',
      'è',
      'ı',
      '🐶',
      '🐱',
    ];
    final ids = keys.map(customTypeId).toSet();
    expect(ids, hasLength(keys.length));
  });

  test('no id has a /, a + or padding', () {
    for (final key in ['', 'a', 'ab', 'abc', 'vet visit', '🐶', '\u{fbff}', '?>']) {
      expect(customTypeId(key), matches(RegExp(r'^c_[A-Za-z0-9_-]{43}$')), reason: key);
    }
  });

  test('a 1-character name with many accent marks stays under 1,500 bytes', () {
    final longest = 'e${'\u0301' * 399}';
    expect(validTypeName(longest), longest);
    expect(utf8.encode(customTypeId(matchKey(longest))).length, lessThan(1500));
    final longKey = matchKey('e${'\u0301' * 800}');
    expect(utf8.encode(longKey).length, greaterThan(1500));
    expect(utf8.encode(customTypeId(longKey)).length, lessThan(1500));
  });
}
