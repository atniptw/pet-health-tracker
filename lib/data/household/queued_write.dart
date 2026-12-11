import 'dart:async';

import '../report_failure.dart';

/// Starts [write] without waiting for the server, so saving works offline
/// (research §11). A write that fails, at once or when the server refuses
/// it, is reported through [reportFailure], without its own error.
void queueWrite(String what, Future<void> Function() write) {
  final stack = StackTrace.current;
  unawaited(Future.sync(write).catchError((Object _) => reportFailure(what, stack)));
}
