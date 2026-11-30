import 'dart:convert';

import 'package:crypto/crypto.dart';

/// A household custom type's document id: `c_` and the unpadded base64url of
/// the SHA-256 of [matchKey]'s UTF-8 bytes, so members who add the same name
/// offline write the same type, and any name fits Firestore's id limit.
String customTypeId(String matchKey) {
  final digest = sha256.convert(utf8.encode(matchKey)).bytes;
  return 'c_${base64Url.encode(digest).replaceAll('=', '')}';
}
