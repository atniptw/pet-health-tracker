import '../domain/built_in_event_types.dart';
import '../domain/event_type.dart';
import '../domain/names.dart';
import 'repositories.dart';

/// Orders custom types by name ignoring case, then by id.
final compareTypesByName = byName<EventType>(name: (type) => type.name, id: (type) => type.id);

/// The built-in type with [id], or null for any other id.
EventType? builtInTypeWithId(String id) =>
    builtInEventTypes.where((type) => type.id == id).firstOrNull;

/// The type among [types] whose name has [key] as its [matchKey].
EventType? typeWithKey(Iterable<EventType> types, String key) =>
    types.where((type) => matchKey(type.name) == key).firstOrNull;

/// The type [typed] names by [matchKey]: a built-in type first, then one of
/// [custom]; null if the name is new.
EventType? typeMatching(String typed, Iterable<EventType> custom) {
  final key = matchKey(typed);
  return typeWithKey(builtInEventTypes, key) ?? typeWithKey(custom, key);
}

/// The built-in types in their order, then the custom types of [custom]
/// that aren't removed.
List<EventType> offeredTypes(List<EventType> custom) => [
  ...builtInEventTypes,
  ...shownCustom(custom),
];

/// The custom types of [custom] that aren't removed.
List<EventType> shownCustom(List<EventType> custom) => [
  for (final type in custom)
    if (!type.removed) type,
];

/// The detail questions of the type [choice] names in [types]; none for a
/// typed name matching no type, since a new custom type has none.
Future<List<DetailQuestion>> questionsFor(EventTypeRepository types, TypeChoice choice) async {
  switch (choice) {
    case ExistingType(:final typeId):
      return (await types.byId(typeId)).questions;
    case NewTypeName(:final name):
      return types.match(name)?.questions ?? const [];
  }
}
