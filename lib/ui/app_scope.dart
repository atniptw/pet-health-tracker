import 'package:flutter/widgets.dart';

import '../data/repositories.dart';
import '../domain/household.dart';
import 'invite/scan_screen.dart';

/// Gives the widgets below it the app's repositories and the camera.
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.pets,
    required this.eventTypes,
    required this.events,
    this.accounts,
    this.households,
    this.invites,
    this.camera,
    this.signedIn = false,
    this.household,
    this.showHousehold,
    this.phoneHasRecords,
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

  /// Scans invite codes; null where signing in isn't offered.
  final ScanCamera? camera;

  final bool signedIn;

  /// The household the event log is of; null for the phone's own.
  final Household? household;

  /// Makes one of the person's households the current one and shows its log.
  final void Function(String householdId)? showHousehold;

  /// Whether there are pets or events on the phone. A failed read is reported
  /// and gives false.
  final Future<bool> Function()? phoneHasRecords;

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
      camera != oldWidget.camera ||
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
