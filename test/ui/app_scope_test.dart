import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/domain/household.dart';
import 'package:pet_health_tracker/ui/app_scope.dart';

import '../support/household_app.dart';
import '../support/test_app.dart';

void main() {
  testWidgets('of finds the repositories', (tester) async {
    final app = (await tester.runAsync(openTestApp))!;
    late AppScope found;

    await tester.pumpWidget(
      app.wrap(
        Builder(
          builder: (context) {
            found = AppScope.of(context);
            return const SizedBox();
          },
        ),
      ),
    );

    expect(found.pets, same(app.pets));
    expect(found.eventTypes, same(app.eventTypes));
    expect(found.events, same(app.events));
  });

  testWidgets('of with no AppScope above fails', (tester) async {
    late Object error;

    await tester.pumpWidget(
      Builder(
        builder: (context) {
          try {
            AppScope.of(context);
          } catch (e) {
            error = e;
          }
          return const SizedBox();
        },
      ),
    );

    expect(error, isA<AssertionError>());
  });

  test('updateShouldNotify is true only when something it holds changes', () async {
    final first = HouseholdApp(await openTestApp());
    final second = HouseholdApp(await openTestApp());
    AppScope scope([String? changed]) {
      HouseholdApp from(String name) => name == changed ? second : first;
      return AppScope(
        pets: from('pets').phone.pets,
        eventTypes: from('eventTypes').phone.eventTypes,
        events: from('events').phone.events,
        accounts: from('accounts').accounts,
        households: from('households').households,
        invites: from('invites').invites,
        camera: from('camera').camera.call,
        signedIn: changed == 'signedIn',
        household: changed == 'household'
            ? const Household(id: 'home', name: 'Home', ownerId: 'sam')
            : null,
        asksToBring: changed == 'asksToBring',
        child: const SizedBox(),
      );
    }

    expect(scope().updateShouldNotify(scope()), isFalse);
    for (final changed in [
      'pets',
      'eventTypes',
      'events',
      'accounts',
      'households',
      'invites',
      'camera',
      'signedIn',
      'household',
      'asksToBring',
    ]) {
      expect(scope(changed).updateShouldNotify(scope()), isTrue, reason: changed);
    }
  });
}
