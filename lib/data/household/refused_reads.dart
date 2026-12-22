import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

/// [reads] until the rules refuse them, then null and done; other errors
/// pass through. The rules refuse a household's documents to anyone who
/// isn't a member, so a refusal means the person no longer is.
Stream<T?> nullOnceRefused<T>(Stream<T?> reads) => reads.transform(
  StreamTransformer.fromHandlers(
    handleError: (error, stack, sink) {
      if (error is FirebaseException && error.code == 'permission-denied') {
        sink
          ..add(null)
          ..close();
      } else {
        sink.addError(error, stack);
      }
    },
  ),
);
