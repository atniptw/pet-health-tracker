import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/household.dart';
import 'package:pet_health_tracker/domain/pet.dart';
import 'package:pet_health_tracker/ui/app_scope.dart';
import 'package:pet_health_tracker/ui/household/moving_records.dart';
import 'package:pet_health_tracker/ui/household/start_household_screen.dart';
import 'package:pet_health_tracker/ui/log/log_screen.dart';

import '../../support/household_app.dart';
import '../../support/test_app.dart';

/// Households whose creating and moving end as the test says.
class _Households implements HouseholdRepository {
  final created = <Completer<Household>>[];
  final moves = <({String id, Completer<void> done, void Function()? progress})>[];

  @override
  Future<Household> create() {
    created.add(Completer());
    return created.last.future;
  }

  @override
  Future<void> bringPhoneRecords(
    String householdId, {
    Map<String, String> samePets = const {},
    void Function()? onProgress,
  }) {
    final done = Completer<void>();
    moves.add((id: householdId, done: done, progress: onProgress));
    return done.future;
  }

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

const home = Household(id: 'home', name: "Sam's household", ownerId: 'sam');

void main() {
  late TestApp phone;

  setUp(() async => phone = await openTestApp());

  final again = find.widgetWithText(FilledButton, 'Try again');

  /// Opens Start a household from a screen above the first.
  Future<void> open(WidgetTester tester) async {
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (context) => TextButton(
            onPressed: () => StartHouseholdScreen.open(context),
            child: const Text('start'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();
  }

  testWidgets("002-US1-S1: makes the person's household, moves every pet and event into it, and "
      'opens Log for it', (tester) async {
    final max = await phone.pets.add(name: 'Max', species: Species.dog);
    final event = await phone.events.log(
      petId: max.id,
      type: ExistingType('vomiting'),
      occurredAt: phone.clock(),
    );
    final app = HouseholdApp(phone);
    await app.accounts.signIn(SignInMethod.google);
    await tester.pumpWidget(app.wrap(LogScreen(clock: phone.clock)));
    await tester.pumpAndSettle();

    await open(tester);

    final household = (await app.firestore.collection('households').get()).docs.single;
    expect(household.data()['name'], "Sam's household");
    expect(household.data()['ownerId'], 'sam');
    final path = 'households/${household.id}';
    expect((await app.firestore.collection('$path/pets').get()).docs.single.id, max.id);
    expect((await app.firestore.collection('$path/events').get()).docs.single.id, event.id);
    final left = await phone.records.read();
    expect([...left.pets, ...left.events], isEmpty);
    expect(find.byType(StartHouseholdScreen), findsNothing);
    final shown = AppScope.of(tester.element(find.byType(LogScreen))).pets;
    expect(shown, isNot(same(phone.pets)));
    expect(find.widgetWithText(ListView, 'Max'), findsOneWidget);
  });

  testWidgets('002-US1-S2: with nothing on the phone, makes an empty household', (tester) async {
    final app = HouseholdApp(phone);
    await app.accounts.signIn(SignInMethod.google);
    await tester.pumpWidget(app.wrap(const Text('log')));
    await tester.pumpAndSettle();

    await open(tester);

    final household = (await app.firestore.collection('households').get()).docs.single;
    expect(household.data()['ownerId'], 'sam');
    expect((await app.firestore.collection('households/${household.id}/pets').get()).docs, isEmpty);
    expect(find.text('log'), findsOneWidget);
  });

  group('when it does not finish', () {
    late _Households households;
    late List<String> shown;

    setUp(() {
      households = _Households();
      shown = [];
    });

    Future<void> openStart(WidgetTester tester) async {
      await tester.pumpWidget(
        AppScope(
          pets: phone.pets,
          eventTypes: phone.eventTypes,
          events: phone.events,
          households: households,
          showHousehold: shown.add,
          child: const MaterialApp(home: Scaffold(body: Text('log'))),
        ),
      );
      await open(tester);
    }

    Future<void> tryAgain(WidgetTester tester) async {
      await tester.tap(again);
      await tester.pump();
    }

    testWidgets('002-SC-004: a move that failed carries on into the household already created', (
      tester,
    ) async {
      await openStart(tester);
      households.created.single.complete(home);
      await tester.pump();
      households.moves.single.done.completeError(Exception('offline'));
      await tester.pump();
      expect(tester.takeException(), isA<StateError>());

      await tryAgain(tester);

      expect(households.created, hasLength(1));
      expect(households.moves.map((move) => move.id), ['home', 'home']);
      households.moves.last.done.complete();
      await tester.pumpAndSettle();
      expect(find.text('log'), findsOneWidget);
    });

    testWidgets('002-SC-004: with the records already moving into another household, opens Log for '
        'that one', (tester) async {
      await openStart(tester);
      final other = Completer<void>();
      households.created.single.completeError(
        AlreadyMoving('mum', householdName: 'Mum', done: other.future, tryAgain: (_) async {}),
      );
      await tester.pumpAndSettle();
      expect(find.text('Your pets and events are already moving into Mum.'), findsOneWidget);
      expect(shown, isEmpty);

      other.complete();
      await tester.pumpAndSettle();

      expect(shown, ['mum']);
      expect(find.text('log'), findsOneWidget);
      expect(households.moves, isEmpty);
    });

    testWidgets('a household that failed to be created is created on "Try again"', (tester) async {
      await openStart(tester);
      households.created.single.completeError(Exception('offline'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isA<StateError>());
      expect(households.moves, isEmpty);

      await tryAgain(tester);

      expect(households.created, hasLength(2));
    });

    testWidgets('002-SC-004: a household still being created after 30 seconds is never created '
        'twice', (tester) async {
      await openStart(tester);
      await tester.pump(moveStallLimit);

      await tryAgain(tester);
      households.created.single.complete(home);
      await tester.pump();

      expect(households.created, hasLength(1));
      for (final move in households.moves) {
        move.done.complete();
      }
      await tester.pumpAndSettle();
      expect(find.text('log'), findsOneWidget);
    });

    testWidgets('creating the household and each batch of the move count as progress', (
      tester,
    ) async {
      await openStart(tester);
      await tester.pump(const Duration(seconds: 20));
      households.created.single.complete(home);
      await tester.pump();
      await tester.pump(const Duration(seconds: 20));
      expect(again, findsNothing);

      households.moves.single.progress!();
      await tester.pump(const Duration(seconds: 20));
      expect(again, findsNothing);

      await tester.pump(const Duration(seconds: 10));
      expect(again, findsOneWidget);
    });

    testWidgets('002-SC-004: going back leads to Log, not to starting another household', (
      tester,
    ) async {
      await openStart(tester);

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('log'), findsOneWidget);
      expect(find.text('start', skipOffstage: false), findsNothing);
    });
  });
}
