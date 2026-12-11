import '../../data/report_failure.dart';

/// Reports a failed read through [reportFailure], without the read's own
/// error.
void reportReadFailure(String what, StackTrace stack) => reportFailure(what, stack);
