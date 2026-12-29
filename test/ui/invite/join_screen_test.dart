import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/household.dart';
import 'package:pet_health_tracker/domain/invite.dart';
import 'package:pet_health_tracker/domain/pet.dart';
import 'package:pet_health_tracker/ui/app_scope.dart';
import 'package:pet_health_tracker/ui/invite/join_screen.dart';
import 'package:pet_health_tracker/ui/log/log_screen.dart';

import '../../support/household_app.dart';
import '../../support/screen_checks.dart';
import '../../support/test_app.dart';

/// Invites whose joining the test answers.
class _Invites implements InviteRepository {
  final joins = <({InviteCode code, Completer<Household> answer})>[];

  @override
  Future<Household> join(InviteCode code) {
    joins.add((code: code, answer: Completer()));
    return joins.last.answer.future;
  }

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Households whose moves the test ends.
class _Households implements HouseholdRepository {
  final moves = <({String id, Completer<void> done})>[];

  @override
  Future<List<SamePetQuestion>> samePets(String householdId) async => const [];

  @override
  Future<void> bringPhoneRecords(
    String householdId, {
    Map<String, String> samePets = const {},
    void Function()? onProgress,
  }) {
    moves.add((id: householdId, done: Completer()));
    return moves.last.done.future;
  }

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

const code = InviteCode(householdId: 'mum', token: 'AAAAAAAAAAAAAAAAAAAAAA');
const mum = Household(id: 'mum', name: 'Mum', ownerId: 'mum');

void main() {
  late TestApp phone;

  setUp(() async => phone = await openTestApp());

  final bring = find.text('Bring the pets and events on this phone into Mum');
  final keep = find.text('Keep them in a household of your own');
  final go = find.widgetWithText(FilledButton, 'Continue');
  final tryAgain = find.widgetWithText(FilledButton, 'Try again');
  final offline = find.text('You need to be online to join');

  bool enabled(WidgetTester tester) => tester.widget<FilledButton>(go).onPressed != null;

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  void push(WidgetTester tester) => unawaited(
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(MaterialPageRoute<void>(builder: (_) => const JoinScreen(code: code))),
  );

  group('in the app', () {
    late HouseholdApp app;

    setUp(() async {
      app = HouseholdApp(phone);
      await app.firestore.doc('households/mum').set({'name': 'Mum', 'ownerId': 'mum'});
      await app.firestore.doc('households/mum/pets/bo').set({
        'name': 'Bo',
        'species': 'dog',
        'archived': false,
        'createdAt': Timestamp.fromDate(phone.clock()),
      });
      await app.firestore.doc('households/mum/invites/${code.token}').set({'status': 'pending'});
      await app.accounts.signIn(SignInMethod.google);
    });

    Future<String> logOnPhone(String petName) async {
      final pet = await phone.pets.add(name: petName, species: Species.dog);
      final event = await phone.events.log(
        petId: pet.id,
        type: ExistingType('vomiting'),
        occurredAt: phone.clock(),
      );
      return event.id;
    }

    Future<List<Map<String, dynamic>>> docs(String path) async => [
      for (final doc in (await app.firestore.collection(path).get()).docs)
        {'id': doc.id, ...doc.data()},
    ];

    /// Opens the app and joins with [code] from its first screen.
    Future<void> join(WidgetTester tester) async {
      await tester.pumpWidget(app.whole());
      await tester.pumpAndSettle();
      push(tester);
      await tester.pumpAndSettle();
    }

    void expectLogOfMum() {
      expect(find.byType(JoinScreen), findsNothing);
      expect(find.byType(LogScreen), findsOneWidget);
      expect(find.widgetWithText(AppBar, 'Mum'), findsOneWidget);
    }

    testWidgets('002-US2-S1: with nothing on the phone, joins as a Member straight away and opens '
        'Log for the household', (tester) async {
      await join(tester);

      expectLogOfMum();
      expect(find.widgetWithText(ListView, 'Bo'), findsOneWidget);
      final member = (await docs('households/mum/members')).single;
      expect((member['id'], member['role']), ('sam', 'member'));
    });

    testWidgets('002-US2-S1: joining another household while in one opens Log for the one joined', (
      tester,
    ) async {
      await app.addHousehold('home', name: 'Home', petName: 'Mia');

      await join(tester);

      expectLogOfMum();
    });

    testWidgets('002-US2-S4 002-FR-002: bringing the pets and events on the phone moves them into '
        'the household joined', (tester) async {
      final event = await logOnPhone('Rex');
      await join(tester);

      expect(find.byType(JoinScreen), findsOneWidget);
      expect(await docs('households/mum/members'), hasLength(1));
      expect(enabled(tester), isFalse);
      await expectAccessible(tester);
      await tap(tester, bring);
      await tap(tester, go);

      expectLogOfMum();
      expect((await docs('households/mum/events')).single['id'], event);
      expect(await phone.records.any(), isFalse);
      expect(await docs('households'), hasLength(1));
    });

    testWidgets('002-US2-S4 002-FR-002: keeping them moves them into a household of their own, and '
        'opens Log for the one joined', (tester) async {
      final event = await logOnPhone('Bo');
      await join(tester);

      await tap(tester, keep);
      expect(find.byType(ChoiceChip), findsNothing);
      await tap(tester, go);

      expectLogOfMum();
      final own = (await docs('households')).singleWhere((home) => home['ownerId'] == 'sam');
      expect(own['name'], "Sam's household");
      expect((await docs('households/${own['id']}/events')).single['id'], event);
      expect(await docs('households/mum/events'), isEmpty);
      expect(await phone.records.any(), isFalse);
    });

    testWidgets("002-US2-S5 002-FR-002: a pet that is the same one as the household's gives it its "
        'events', (tester) async {
      final event = await logOnPhone('bo');
      await join(tester);

      await tap(tester, bring);
      expect(find.text("Is your bo the same pet as Mum's Bo?"), findsOneWidget);
      expect(enabled(tester), isFalse);
      await expectAccessible(tester);
      await tap(tester, find.text('Same pet'));
      await tap(tester, go);

      expect((await docs('households/mum/pets')).single['id'], 'bo');
      final moved = (await docs('households/mum/events')).single;
      expect((moved['id'], moved['petId']), (event, 'bo'));
    });

    testWidgets('002-US2-S5 002-FR-002: a different pet of the same name is kept separately', (
      tester,
    ) async {
      await logOnPhone('Bo');
      await join(tester);

      await tap(tester, bring);
      await tap(tester, find.text('Different pet'));
      await tap(tester, go);

      expect(await docs('households/mum/pets'), hasLength(2));
      expect((await docs('households/mum/events')).single['petId'], isNot('bo'));
    });
  });

  group('step by step', () {
    late _Invites invites;
    late _Households households;
    late List<String> shown;
    late Future<bool> Function() phoneHasRecords;

    setUp(() {
      invites = _Invites();
      households = _Households();
      shown = [];
      phoneHasRecords = () async => false;
    });

    Widget scoped({_Invites? from}) => AppScope(
      pets: phone.pets,
      eventTypes: phone.eventTypes,
      events: phone.events,
      households: households,
      invites: from ?? invites,
      showHousehold: shown.add,
      phoneHasRecords: () => phoneHasRecords(),
      child: const MaterialApp(home: Scaffold(body: Text('log'))),
    );

    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(scoped());
      push(tester);
      await tester.pumpAndSettle();
    }

    Future<void> refuse(WidgetTester tester, Object error) async {
      invites.joins.last.answer.completeError(error);
      await tester.pumpAndSettle();
    }

    void expectReported(WidgetTester tester, String what) => expect(
      tester.takeException(),
      isA<StateError>().having((error) => error.message, 'message', '$what failed'),
    );

    for (final (reason, message) in [
      (InviteRefusal.used, 'This invite has already been used'),
      (InviteRefusal.cancelled, 'This invite was cancelled'),
      (InviteRefusal.expired, 'This invite has expired. Ask for a new one.'),
      (InviteRefusal.notAnInvite, "That isn't an invite code"),
    ]) {
      testWidgets('002-US2-S3: a code refused as ${reason.name} → "$message"', (tester) async {
        await open(tester);
        expect(find.text(message), findsNothing);

        await refuse(tester, InviteRefused(reason));

        expect(find.text(message), findsOneWidget);
        expect(tryAgain, findsNothing);
        expect(shown, isEmpty);
        await expectAccessible(tester);
      });
    }

    testWidgets('joining that fails says to be online, and "Try again" uses the same code', (
      tester,
    ) async {
      await open(tester);
      expect(offline, findsNothing);
      await refuse(tester, Exception(code));

      expectReported(tester, 'Joining the household');
      expect(offline, findsOneWidget);
      await expectAccessible(tester);

      await tester.tap(tryAgain);
      await tester.pump();
      expect(offline, findsNothing);
      expect(invites.joins.map((join) => join.code), [code, code]);

      invites.joins.last.answer.complete(mum);
      await tester.pumpAndSettle();
      expect(shown, ['mum']);
      expect(find.text('log'), findsOneWidget);
    });

    testWidgets('002-US2-S3: a code that has expired by "Try again" says so', (tester) async {
      await open(tester);
      await refuse(tester, Exception('offline'));
      expectReported(tester, 'Joining the household');
      await tester.tap(tryAgain);

      await refuse(tester, const InviteRefused(InviteRefusal.expired));

      expect(find.text('This invite has expired. Ask for a new one.'), findsOneWidget);
      expect(offline, findsNothing);
    });

    testWidgets('002-SC-004: with the records already moving into another household, opens Log for '
        'that one', (tester) async {
      phoneHasRecords = () async => true;
      await open(tester);
      invites.joins.single.answer.complete(mum);
      await tester.pumpAndSettle();
      await tap(tester, bring);
      await tap(tester, go);
      expect(households.moves.single.id, 'mum');
      final other = Completer<void>();

      households.moves.single.done.completeError(
        AlreadyMoving('home', householdName: 'Home', done: other.future, tryAgain: (_) async {}),
      );
      await tester.pumpAndSettle();
      expect(find.text('Your pets and events are already moving into Home.'), findsOneWidget);
      other.complete();
      await tester.pumpAndSettle();

      expect(shown, ['home']);
      expect(find.text('log'), findsOneWidget);
    });

    testWidgets('joins once when something else changes', (tester) async {
      await open(tester);
      final others = _Invites();

      await tester.pumpWidget(scoped(from: others));
      await tester.pumpAndSettle();

      expect(invites.joins, hasLength(1));
      expect(others.joins, isEmpty);
    });

    for (final (how, end) in [
      ('joined', (Completer<Household> answer) => answer.complete(mum)),
      (
        'refused',
        (Completer<Household> answer) =>
            answer.completeError(const InviteRefused(InviteRefusal.used)),
      ),
      ('failed', (Completer<Household> answer) => answer.completeError(Exception('offline'))),
    ]) {
      testWidgets('going back before it has $how shows nothing more', (tester) async {
        await open(tester);
        await tester.pageBack();
        await tester.pumpAndSettle();

        end(invites.joins.single.answer);
        await tester.pumpAndSettle();

        if (how == 'failed') expectReported(tester, 'Joining the household');
        expect(tester.takeException(), isNull);
        expect(shown, isEmpty);
        expect(find.text('log'), findsOneWidget);
      });
    }
  });
}
