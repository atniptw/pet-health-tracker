import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/household/household_log.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/household.dart';
import 'package:pet_health_tracker/domain/pet.dart';
import 'package:pet_health_tracker/ui/account/sign_in_screen.dart';
import 'package:pet_health_tracker/ui/app_scope.dart';
import 'package:pet_health_tracker/ui/history/event_tile.dart';
import 'package:pet_health_tracker/ui/household/bring_records_screen.dart';
import 'package:pet_health_tracker/ui/household/moving_records.dart';
import 'package:pet_health_tracker/ui/log/log_screen.dart';

import '../../support/household_app.dart';
import '../../support/robot.dart';
import '../../support/screen_checks.dart';
import '../../support/test_app.dart';

/// The person's households as the test sends them, whose same-named pets,
/// creating and moving end as the test says.
class _Households implements HouseholdRepository {
  final mine = StreamController<List<Household>>();
  final asked = <({String id, Completer<List<SamePetQuestion>> questions})>[];
  final moves =
      <
        ({String id, Map<String, String> samePets, Completer<void> done, void Function()? progress})
      >[];
  var created = 0;

  /// Completes when a household may be created.
  Future<void>? mayCreate;

  void close() => unawaited(mine.close());

  /// A new stream per call, so a restarted one shows.
  @override
  Stream<List<Household>> watchMine() => mine.stream.map((sent) => sent);

  @override
  Future<List<SamePetQuestion>> samePets(String householdId) {
    asked.add((id: householdId, questions: Completer()));
    return asked.last.questions.future;
  }

  @override
  Future<Household> create() async {
    created++;
    await mayCreate;
    return const Household(id: 'new', name: "Sam's household", ownerId: 'sam');
  }

  @override
  Future<void> bringPhoneRecords(
    String householdId, {
    Map<String, String> samePets = const {},
    void Function()? onProgress,
  }) {
    moves.add((id: householdId, samePets: samePets, done: Completer(), progress: onProgress));
    return moves.last.done.future;
  }

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

const home = Household(id: 'home', name: 'Home', ownerId: 'sam');
const mum = Household(id: 'mum', name: 'Mum', ownerId: 'mum');
const max = SamePetQuestion(
  phonePetId: 'phone-max',
  phonePetName: 'max',
  householdPetId: 'home-max',
  householdPetName: 'Max',
);

void main() {
  late TestApp phone;

  setUp(() async => phone = await openTestApp());

  final bring = find.widgetWithText(FilledButton, 'Bring them');
  const stillHere = "Your pets and events are still on this phone. Try again when you're online.";

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  bool enabled(WidgetTester tester) => tester.widget<FilledButton>(bring).onPressed != null;

  group('in the app', () {
    late HouseholdApp app;

    setUp(() async {
      app = HouseholdApp(phone);
      await app.addHousehold('home', name: 'Home', petName: 'Mia');
      await app.addHousehold('mum', name: 'Mum', petName: 'Bo');
    });

    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(app.whole());
      await tester.pumpAndSettle();
    }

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

    testWidgets('002-EC-05 002-EC-06: signing in a second time on a phone with records asks where '
        "they go, then shows them with that household's own", (tester) async {
      final event = await logOnPhone('Rex');
      await open(tester);
      await tap(tester, find.byTooltip('Menu'));
      await tap(tester, find.text('Share with others'));
      await tap(tester, find.text('Continue with Google'));

      expect(find.byType(BringRecordsScreen), findsOneWidget);
      expect(find.byType(SignInScreen, skipOffstage: false), findsNothing);
      expect(find.text('Bring the pets and events on this phone into'), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('A new household of my own'), findsOneWidget);
      expect(enabled(tester), isFalse);

      await tap(tester, find.text('Mum'));
      await tap(tester, bring);

      expect(find.byType(BringRecordsScreen), findsNothing);
      expect(find.widgetWithText(AppBar, 'Mum'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Bo'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Rex'), findsOneWidget);
      expect((await docs('households/mum/events')).single['id'], event);
      expect(await docs('households/home/events'), isEmpty);
      expect(await phone.records.any(), isFalse);
    });

    testWidgets('002-EC-05: signing in on a phone with no records shows the household, its pets '
        'and the events logged on the first phone', (tester) async {
      final first = await openHouseholdLog(
        app.firestore,
        phone.settings,
        phone.clock,
        phone.ids,
        householdId: 'home',
        uid: 'sam',
      );
      await first.events.log(
        petId: (await docs('households/home/pets')).single['id'] as String,
        type: ExistingType('vomiting'),
        occurredAt: phone.clock(),
      );
      await app.accounts.signIn(SignInMethod.google);
      await open(tester);

      expect(find.byType(BringRecordsScreen), findsNothing);
      expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
      expect(find.widgetWithText(ListView, 'Mia'), findsOneWidget);
      await Robot(tester).openHistory('Mia');
      expect(
        find.descendant(of: find.byType(EventTile), matching: find.text('Vomiting')),
        findsOneWidget,
      );
    });

    testWidgets('002-EC-06: a pet that is the same one as in the household gives it its events', (
      tester,
    ) async {
      final event = await logOnPhone('mia');
      await app.accounts.signIn(SignInMethod.google);
      await open(tester);
      final mia = (await docs('households/home/pets')).single['id'];

      await tap(tester, find.text('Home').last);
      expect(find.text("Is your mia the same pet as Home's Mia?"), findsOneWidget);
      expect(enabled(tester), isFalse);
      await expectAccessible(tester);
      await tap(tester, find.text('Same pet'));
      await tap(tester, bring);

      expect((await docs('households/home/pets')).single['id'], mia);
      final moved = (await docs('households/home/events')).single;
      expect((moved['id'], moved['petId']), (event, mia));
    });

    testWidgets('002-EC-06: a new household of their own holds only what was on the phone', (
      tester,
    ) async {
      await logOnPhone('Mia');
      await app.accounts.signIn(SignInMethod.google);
      await open(tester);

      await tap(tester, find.text('A new household of my own'));
      expect(find.byType(ChoiceChip), findsNothing);
      await tap(tester, bring);

      expect(find.widgetWithText(AppBar, "Sam's household"), findsOneWidget);
      expect(find.widgetWithText(ListView, 'Mia'), findsOneWidget);
      expect(await docs('households'), hasLength(3));
      expect(await docs('households/home/pets'), hasLength(1));
    });

    testWidgets("002-EC-06: going back opens the household's log, keeps the records on the phone, "
        'and does not ask again until the app opens again', (tester) async {
      await logOnPhone('Rex');
      await app.accounts.signIn(SignInMethod.google);
      await open(tester);
      await tap(tester, find.byType(BackButton));

      expect(find.byType(LogScreen), findsOneWidget);
      expect(find.widgetWithText(ListView, 'Mia'), findsOneWidget);
      await app.households.rename('home', 'The Smiths');
      await tester.pumpAndSettle();
      expect(find.byType(BringRecordsScreen), findsNothing);
      expect(await phone.records.any(), isTrue);

      await tester.pumpWidget(const SizedBox());
      await open(tester);
      expect(find.byType(BringRecordsScreen), findsOneWidget);
    });

    testWidgets('002-EC-06: asks again at another sign-in while the app stays open', (
      tester,
    ) async {
      await logOnPhone('Rex');
      await app.accounts.signIn(SignInMethod.google);
      await open(tester);
      await tap(tester, find.byType(BackButton));

      await app.accounts.signOut();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListView, 'Rex'), findsOneWidget);
      await app.accounts.signIn(SignInMethod.google);
      await tester.pumpAndSettle();

      expect(find.byType(BringRecordsScreen), findsOneWidget);
    });

    testWidgets('002-SC-004: signing in again after a move was cut short finishes it, rather than '
        'asking and leaving records in two households', (tester) async {
      final event = await logOnPhone('Rex');
      await phone.settings.setMovingToHousehold('mum');
      await open(tester);

      await app.accounts.signIn(SignInMethod.google);
      await tester.pumpAndSettle();

      expect(find.byType(BringRecordsScreen), findsNothing);
      expect((await docs('households/mum/events')).single['id'], event);
      expect(await phone.records.any(), isFalse);
      expect(find.byType(LogScreen), findsOneWidget);
    });

    testWidgets('002-SC-004: a move into a household they are no longer in is dropped, and its '
        'records are asked about', (tester) async {
      await logOnPhone('Rex');
      await phone.settings.setMovingToHousehold('elsewhere');
      await app.accounts.signIn(SignInMethod.google);

      await open(tester);

      expect(find.byType(BringRecordsScreen), findsOneWidget);
      expect(await phone.settings.movingToHousehold(), isNull);
    });
  });

  group('step by step', () {
    late _Households households;
    late List<String> shown;

    setUp(() {
      households = _Households();
      addTearDown(households.close);
      shown = [];
    });

    Widget scoped(_Households households, {bool signedIn = false}) => AppScope(
      pets: phone.pets,
      eventTypes: phone.eventTypes,
      events: phone.events,
      households: households,
      signedIn: signedIn,
      showHousehold: shown.add,
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => BringRecordsScreen.open(context),
            child: const Text('log'),
          ),
        ),
      ),
    );

    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(scoped(households));
      await tester.tap(find.text('log'));
      households.mine.add([home, mum]);
      await tester.pumpAndSettle();
    }

    void expectReported(WidgetTester tester, String what) => expect(
      tester.takeException(),
      isA<StateError>().having((e) => e.message, 'message', '$what failed'),
    );

    testWidgets('is accessible, and waits for the questions before moving', (tester) async {
      await open(tester);
      await expectAccessible(tester);

      await tap(tester, find.text('Home'));
      expect(enabled(tester), isFalse);

      households.asked.single.questions.complete([]);
      await tester.pumpAndSettle();
      expect(enabled(tester), isTrue);
    });

    testWidgets('002-EC-06: answers go with the move, and another pick asks its own questions', (
      tester,
    ) async {
      await open(tester);
      await tap(tester, find.text('Home'));
      households.asked.single.questions.complete([max]);
      await tester.pumpAndSettle();
      await tap(tester, find.text('Same pet'));
      expect(enabled(tester), isTrue);

      await tap(tester, find.text('Mum'));
      expect(find.text('Same pet'), findsNothing);
      await tap(tester, find.text('Home'));
      households.asked.last.questions.complete([max]);
      await tester.pumpAndSettle();
      expect(enabled(tester), isFalse);
      await tap(tester, find.text('Same pet'));
      await tester.tap(bring);
      await tester.pump();

      expect(find.text('Moving your pets and events…'), findsOneWidget);
      expect(households.moves.single.id, 'home');
      expect(households.moves.single.samePets, {'phone-max': 'home-max'});
      households.moves.single.done.complete();
      await tester.pumpAndSettle();
      expect(shown, ['home']);
      expect(find.text('log'), findsOneWidget);
    });

    testWidgets('questions that arrive after another pick are not shown', (tester) async {
      await open(tester);
      await tap(tester, find.text('Home'));
      await tap(tester, find.text('Mum'));

      households.asked.first.questions.complete([max]);
      await tester.pumpAndSettle();

      expect(find.byType(ChoiceChip), findsNothing);
      expect(enabled(tester), isFalse);
    });

    testWidgets('questions that arrive after going back do nothing', (tester) async {
      await open(tester);
      await tap(tester, find.text('Home'));
      await tester.pageBack();
      await tester.pumpAndSettle();

      households.asked.single.questions.complete([max]);
      await tester.pumpAndSettle();

      expect(find.text('log'), findsOneWidget);
    });

    testWidgets(
      'questions that cannot be read are reported without names, and can be tried again',
      (tester) async {
        await open(tester);
        await tap(tester, find.text('Home'));
        households.asked.single.questions.completeError(Exception('offline, for Max'));
        await tester.pumpAndSettle();

        expectReported(tester, 'Reading the same-named pets');
        expect(find.text(stillHere), findsOneWidget);
        expect(enabled(tester), isFalse);

        await tap(tester, find.text('Try again'));
        expect(find.text(stillHere), findsNothing);
        households.asked.last.questions.complete([]);
        await tester.pumpAndSettle();
        expect(enabled(tester), isTrue);
      },
    );

    testWidgets('002-SC-004: a move that failed runs again into the household already made', (
      tester,
    ) async {
      await open(tester);
      await tap(tester, find.text('A new household of my own'));
      await tester.tap(bring);
      await tester.pump();
      households.moves.single.done.completeError(Exception('offline'));
      await tester.pumpAndSettle();
      expectReported(tester, 'Moving the records');
      expect(find.text(stillHere), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pump();
      households.moves.last.done.complete();
      await tester.pumpAndSettle();

      expect(households.created, 1);
      expect(households.moves.map((move) => move.id), ['new', 'new']);
      expect(shown, ['new']);
    });

    testWidgets('002-SC-004: with the records already moving into another household, opens Log for '
        'that one', (tester) async {
      await open(tester);
      await tap(tester, find.text('Home'));
      households.asked.single.questions.complete([]);
      await tester.pumpAndSettle();
      await tester.tap(bring);
      await tester.pump();
      final other = Completer<void>();
      households.moves.single.done.completeError(
        AlreadyMoving('mum', householdName: 'Mum', done: other.future, tryAgain: (_) async {}),
      );
      await tester.pumpAndSettle();
      expect(find.text('Your pets and events are already moving into Mum.'), findsOneWidget);

      other.complete();
      await tester.pumpAndSettle();

      expect(shown, ['mum']);
      expect(find.text('log'), findsOneWidget);
    });

    testWidgets('a picked household keeps its pick when renamed, and loses it when gone', (
      tester,
    ) async {
      await open(tester);
      await tap(tester, find.text('Home'));
      households.asked.single.questions.complete([max]);
      await tester.pumpAndSettle();
      await tap(tester, find.text('Different pet'));

      households.mine.add([const Household(id: 'home', name: 'The Smiths', ownerId: 'sam'), mum]);
      await tester.pumpAndSettle();
      expect(find.text("Is your max the same pet as The Smiths's Max?"), findsOneWidget);
      expect(enabled(tester), isTrue);

      households.mine.add([mum]);
      await tester.pumpAndSettle();
      expect(find.byType(ChoiceChip), findsNothing);
      expect(enabled(tester), isFalse);
    });

    testWidgets('creating the household and each batch of the move count as progress', (
      tester,
    ) async {
      final creating = Completer<void>();
      households.mayCreate = creating.future;
      await open(tester);
      await tap(tester, find.text('A new household of my own'));
      await tester.tap(bring);
      await tester.pump();
      await tester.pump(const Duration(seconds: 20));
      creating.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 20));
      expect(find.text(stillHere), findsNothing);

      households.moves.single.progress!();
      await tester.pump(const Duration(seconds: 20));
      expect(find.text(stillHere), findsNothing);

      await tester.pump(moveStallLimit);
      expect(find.text(stillHere), findsOneWidget);
    });

    testWidgets('the households stay listed when something else changes', (tester) async {
      await open(tester);

      await tester.pumpWidget(scoped(households, signedIn: true));
      await tester.pumpAndSettle();

      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('other repositories → their households', (tester) async {
      await open(tester);
      final other = _Households();
      addTearDown(other.close);

      await tester.pumpWidget(scoped(other));
      other.mine.add([const Household(id: 'other', name: 'Other', ownerId: 'sam')]);
      await tester.pumpAndSettle();

      expect(find.text('Other'), findsOneWidget);
      expect(find.text('Home'), findsNothing);
    });
  });
}
