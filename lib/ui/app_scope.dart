import 'package:flutter/widgets.dart';

import '../data/repositories.dart';
import '../domain/household.dart';

/// Gives the widgets below it the app's repositories.
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.pets,
    required this.eventTypes,
    required this.events,
    this.accounts,
    this.households,
    this.invites,
    this.signedIn = false,
    this.household,
    this.showHousehold,
    this.asksToBring = false,
    required super.child,
  });

  final PetRepository pets;
  final EventTypeRepository eventTypes;
  final EventRepository events;

  /// Null where signing in isn't offered, as [households] and [invites] are.
  final AccountRepository? accounts;
  final HouseholdRepository? households;
  final InviteRepository? invites;

  final bool signedIn;

  /// The household the event log is of; null for the phone's own.
  final Household? household;

  /// Makes one of the person's households the current one and shows its log.
  final void Function(String householdId)? showHousehold;

  /// Whether to ask where the phone's pets and events go, now that the
  /// person's household shows instead of them.
  final bool asksToBring;

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      pets != oldWidget.pets ||
      eventTypes != oldWidget.eventTypes ||
      events != oldWidget.events ||
      accounts != oldWidget.accounts ||
      households != oldWidget.households ||
      invites != oldWidget.invites ||
      signedIn != oldWidget.signedIn ||
      household != oldWidget.household ||
      asksToBring != oldWidget.asksToBring;

  /// The nearest [AppScope] above [context].
  static AppScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope.of found no AppScope above the context.');
    return scope!;
  }
}
