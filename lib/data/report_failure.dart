import 'package:flutter/foundation.dart';

/// Reports a failed read or write to the app's error handler as a
/// [StateError] saying [what] failed, with [stack]. The failure's own error
/// is left out, since its message can hold the caregiver's data, such as a
/// name.
void reportFailure(String what, StackTrace stack) {
  FlutterError.reportError(
    FlutterErrorDetails(exception: StateError('$what failed'), stack: stack),
  );
}
