import 'package:flutter/widgets.dart';

import '../data/repositories.dart';

/// Gives the widgets below it the app's repositories.
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.pets,
    required this.eventTypes,
    required this.events,
    this.accounts,
    this.households,
    required super.child,
  });

  final PetRepository pets;
  final EventTypeRepository eventTypes;
  final EventRepository events;

  /// Null where signing in isn't offered, as [households] is.
  final AccountRepository? accounts;
  final HouseholdRepository? households;

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      pets != oldWidget.pets ||
      eventTypes != oldWidget.eventTypes ||
      events != oldWidget.events ||
      accounts != oldWidget.accounts ||
      households != oldWidget.households;

  /// The nearest [AppScope] above [context].
  static AppScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope.of found no AppScope above the context.');
    return scope!;
  }
}
