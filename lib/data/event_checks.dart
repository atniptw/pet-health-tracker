import '../domain/medical_event.dart';
import 'repositories.dart';
import 'type_matching.dart';

/// An event's values after the checks logging and editing share.
typedef CheckedEvent = ({DateTime occurredAt, Map<String, Object> details, String? note});

/// [occurredAt] in UTC, [details] checked against the questions of the type
/// [type] names in [types], and [note] through [validNote].
///
/// Throws [ArgumentError] when [occurredAt] is after [now], a detail key
/// isn't one of the type's questions, a value doesn't fit its question, or
/// the note is too long.
Future<CheckedEvent> checkedEvent(
  EventTypeRepository types,
  TypeChoice type,
  DateTime occurredAt,
  Map<String, Object> details,
  String? note,
  DateTime now,
) async {
  if (occurredAt.isAfter(now)) {
    throw ArgumentError('Must not be after now', 'occurredAt');
  }
  return (
    occurredAt: occurredAt.toUtc(),
    details: validDetailsFor(await questionsFor(types, type), details),
    note: validNote(note),
  );
}
