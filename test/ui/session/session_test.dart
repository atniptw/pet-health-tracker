import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/app.dart';
import 'package:pet_health_tracker/data/local/local_settings.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/household.dart';
import 'package:pet_health_tracker/domain/person.dart';
import 'package:pet_health_tracker/domain/pet.dart';
import 'package:pet_health_tracker/ui/app_scope.dart';
import 'package:pet_health_tracker/ui/log/log_screen.dart';
import 'package:pet_health_tracker/ui/session/session.dart';

import '../../support/fake_camera.dart';
import '../../support/household_app.dart';
import '../../support/test_app.dart';

/// Who is signed in, as the test sends it.
class _Accounts implements AccountRepository {
  final person = StreamController<Person?>();

  @override
  Stream<Person?> watchPerson() => person.stream;

  void close() => unawaited(person.close());

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Invites extends Fake implements InviteRepository {}

/// The person's households, as the test sends them, with a stream for each
/// time they are followed.
class _Households implements HouseholdRepository {
  final followed = <StreamController<List<Household>>>[];

  /// The moves run, as the household each goes to and what ends it.
  final moves = <({String id, Completer<void> done, void Function()? progress})>[];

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
  Stream<List<Household>> watchMine() {
    final mine = StreamController<List<Household>>();
    followed.add(mine);
    return mine.stream;
  }

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// [_settings], holding back whether a move is unfinished until [read].
class _SlowSettings implements LocalSettings {
  _SlowSettings(this._settings);

  final LocalSettings _settings;
  final read = Completer<void>();

  @override
  Future<String?> movingToHousehold() async {
    await read.future;
    return _settings.movingToHousehold();
  }

  @override
  Future<void> clearMovingToHousehold() => _settings.clearMovingToHousehold();

  @override
  Future<String?> currentHouseholdId() => _settings.currentHouseholdId();

  @override
  Future<void> setCurrentHouseholdId(String householdId) =>
      _settings.setCurrentHouseholdId(householdId);

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

const sam = Person(uid: 'sam', displayName: 'Sam');
const home = Household(id: 'home', name: 'Home', ownerId: 'sam');
const mum = Household(id: 'mum', name: 'Mum', ownerId: 'mum');

void main() {
  late TestApp phone;

  setUp(() async => phone = await openTestApp());

  group('on the household repositories', () {
    late HouseholdApp app;

    setUp(() => app = HouseholdApp(phone));

    Finder heading(String pet) => find.widgetWithText(ListView, pet);

    Future<void> pumpLog(WidgetTester tester) async {
      await tester.pumpWidget(app.wrap(LogScreen(clock: phone.clock)));
      await tester.pumpAndSettle();
    }

    testWidgets('002-FR-018: signing in swaps the repositories under an open Log screen, which '
        "shows the household's pets, and signing out swaps them back", (tester) async {
      await phone.pets.add(name: 'Rex', species: Species.dog);
      await app.addHousehold('home', name: 'Home', petName: 'Mia');
      await pumpLog(tester);
      expect(heading('Rex'), findsOneWidget);
      final screen = tester.state(find.byType(LogScreen));

      await app.accounts.signIn(SignInMethod.google);
      await tester.pumpAndSettle();

      expect(heading('Mia'), findsOneWidget);
      expect(heading('Rex'), findsNothing);
      expect(tester.state(find.byType(LogScreen)), same(screen));

      await app.accounts.signOut();
      await tester.pumpAndSettle();

      expect(heading('Rex'), findsOneWidget);
      expect(heading('Mia'), findsNothing);
    });

    testWidgets('002-FR-018: in two households, only the current one shows its pets', (
      tester,
    ) async {
      await app.addHousehold('home', name: 'Home', petName: 'Mia');
      await app.addHousehold('mum', name: 'Mum', petName: 'Bo');
      await phone.settings.setCurrentHouseholdId('mum');
      await app.accounts.signIn(SignInMethod.google);

      await pumpLog(tester);

      expect(heading('Bo'), findsOneWidget);
      expect(find.text('Mia'), findsNothing);
    });

    testWidgets('an event logged while signed in goes to the household, by the person', (
      tester,
    ) async {
      await app.addHousehold('home', name: 'Home', petName: 'Mia');
      await app.accounts.signIn(SignInMethod.google);
      await pumpLog(tester);
      final scope = AppScope.of(tester.element(find.byType(LogScreen)));
      final mia = (await scope.pets.watchActive().first).single;

      await scope.events.log(
        petId: mia.id,
        type: ExistingType('vomiting'),
        occurredAt: phone.clock(),
      );

      final events = await app.firestore.collection('households/home/events').get();
      expect(events.docs.single.data()['loggedBy'], 'sam');
      expect(await scope.events.lastLoggedPetId(), mia.id);
      expect(await phone.settings.lastLoggedPetId('home'), mia.id);
    });

    testWidgets('AppScope holds the account and household repositories', (tester) async {
      await pumpLog(tester);

      final scope = AppScope.of(tester.element(find.byType(LogScreen)));

      expect(scope.accounts, same(app.accounts));
      expect(scope.households, same(app.households));
    });

    testWidgets("002-FR-003 002-FR-018: Log's title is the household's name, following a rename", (
      tester,
    ) async {
      await app.addHousehold('home', name: 'Home', petName: 'Mia');
      await pumpLog(tester);
      expect(find.widgetWithText(AppBar, 'Log'), findsOneWidget);

      await app.accounts.signIn(SignInMethod.google);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);

      await app.households.rename('home', 'The Smiths');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'The Smiths'), findsOneWidget);

      await app.accounts.signOut();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Log'), findsOneWidget);
    });
  });

  group('following the person and their households', () {
    late _Accounts accounts;
    late _Households households;

    /// Each household asked for, with the repositories the test answers with.
    late List<({String id, String uid, Completer<LogRepositories> log})> opened;

    setUp(() {
      accounts = _Accounts();
      addTearDown(accounts.close);
      households = _Households();
      opened = [];
    });

    LogRepositories log(TestApp app) =>
        LogRepositories(pets: app.pets, eventTypes: app.eventTypes, events: app.events);

    /// Whether there are records on the phone, or the error reading them.
    late Future<bool> Function() phoneHasRecords;
    setUp(() => phoneHasRecords = () async => false);

    final invites = _Invites();
    final camera = FakeCamera();

    Future<void> pumpSession(WidgetTester tester, {LocalSettings? settings}) => tester.pumpWidget(
      Session(
        phone: log(phone),
        accounts: accounts,
        households: households,
        invites: invites,
        camera: camera.call,
        settings: settings ?? phone.settings,
        openHousehold: (householdId, uid) {
          final answer = Completer<LogRepositories>();
          opened.add((id: householdId, uid: uid, log: answer));
          return answer.future;
        },
        phoneHasRecords: () => phoneHasRecords(),
        loadFailed: App.loadFailed,
        child: const Text('log', textDirection: TextDirection.ltr),
      ),
    );

    Future<void> send(WidgetTester tester, Person? person) async {
      accounts.person.add(person);
      await tester.pumpAndSettle();
    }

    Future<void> list(WidgetTester tester, List<Household> mine) async {
      households.followed.last.add(mine);
      await tester.pumpAndSettle();
    }

    /// Answers the request at [index] and returns the repositories given.
    Future<LogRepositories> answer(WidgetTester tester, int index) async {
      final repositories = log(await openTestApp());
      opened[index].log.complete(repositories);
      await tester.pumpAndSettle();
      return repositories;
    }

    PetRepository shownPets(WidgetTester tester) =>
        AppScope.of(tester.element(find.text('log'))).pets;

    testWidgets('shows nothing until it knows whose records to show', (tester) async {
      await pumpSession(tester);
      expect(find.text('log'), findsNothing);

      await send(tester, sam);
      expect(find.text('log'), findsNothing);

      await list(tester, [home]);
      expect(find.text('log'), findsNothing);

      final shown = await answer(tester, 0);
      expect(opened.single.uid, 'sam');
      expect(shownPets(tester), same(shown.pets));
    });

    testWidgets('signed in with no household yet, the phone log shows', (tester) async {
      await pumpSession(tester);
      await send(tester, sam);

      await list(tester, []);

      expect(shownPets(tester), same(phone.pets));
      expect(opened, isEmpty);
    });

    testWidgets('gives the app the accounts, households, invites and camera', (tester) async {
      await pumpSession(tester);
      await send(tester, null);

      final scope = AppScope.of(tester.element(find.text('log')));
      expect(scope.accounts, same(accounts));
      expect(scope.households, same(households));
      expect(scope.invites, same(invites));
      expect(scope.camera, camera.call);
    });

    testWidgets('says who is signed in and which household is shown, as they change', (
      tester,
    ) async {
      (bool, Household?) shown() {
        final scope = AppScope.of(tester.element(find.text('log')));
        return (scope.signedIn, scope.household);
      }

      await pumpSession(tester);
      await send(tester, null);
      expect(shown(), (false, null));

      await send(tester, sam);
      expect(shown(), (true, null));

      await list(tester, [home, mum]);
      expect(shown(), (true, null));
      await answer(tester, 0);
      expect(shown(), (true, home));

      await send(tester, null);
      expect(shown(), (false, null));
    });

    testWidgets('002-FR-018: with no current household, the first by name becomes it', (
      tester,
    ) async {
      await pumpSession(tester);
      await send(tester, sam);

      await list(tester, [home, mum]);

      expect(opened.single.id, 'home');
      await answer(tester, 0);
      expect(await phone.settings.currentHouseholdId(), 'home');
    });

    testWidgets('002-FR-018: the current household opens, whatever its name', (tester) async {
      await phone.settings.setCurrentHouseholdId('mum');
      await pumpSession(tester);
      await send(tester, sam);

      await list(tester, [home, mum]);

      expect(opened.single.id, 'mum');
      expect(await phone.settings.currentHouseholdId(), 'mum');
    });

    testWidgets('a current household the person is not in is replaced by the first by name', (
      tester,
    ) async {
      await phone.settings.setCurrentHouseholdId('elsewhere');
      await pumpSession(tester);
      await send(tester, sam);

      await list(tester, [home, mum]);

      expect(opened.single.id, 'home');
      await answer(tester, 0);
      expect(await phone.settings.currentHouseholdId(), 'home');
    });

    testWidgets('stays in the open household when the person is renamed or joins another', (
      tester,
    ) async {
      await pumpSession(tester);
      await send(tester, sam);
      await list(tester, [mum]);
      final shown = await answer(tester, 0);

      await send(tester, const Person(uid: 'sam', displayName: 'Samantha'));
      await list(tester, [home, mum]);

      expect(households.followed, hasLength(1));
      expect(opened, hasLength(1));
      expect(shownPets(tester), same(shown.pets));
    });

    testWidgets('no longer in the open household, the next one opens', (tester) async {
      await pumpSession(tester);
      await send(tester, sam);
      await list(tester, [home, mum]);
      await answer(tester, 0);

      await list(tester, [mum]);

      expect(opened.last.id, 'mum');
      final next = await answer(tester, 1);
      expect(shownPets(tester), same(next.pets));
    });

    testWidgets('a household that finishes opening after the person signed out is not shown', (
      tester,
    ) async {
      await pumpSession(tester);
      await send(tester, sam);
      await list(tester, [home]);

      await send(tester, null);
      await answer(tester, 0);

      expect(shownPets(tester), same(phone.pets));
      expect(households.followed.single.hasListener, isFalse);
    });

    testWidgets('of two households being opened, the later one shows', (tester) async {
      await pumpSession(tester);
      await send(tester, sam);
      await list(tester, [home]);
      await list(tester, [mum]);

      final later = await answer(tester, 1);
      await answer(tester, 0);

      expect(shownPets(tester), same(later.pets));
    });

    testWidgets("someone else signing in never sees the first person's household", (tester) async {
      await pumpSession(tester);
      await send(tester, sam);
      await list(tester, [home]);
      await answer(tester, 0);

      await send(tester, const Person(uid: 'mum', displayName: 'Mum'));
      expect(find.text('log'), findsNothing);

      await list(tester, [mum]);
      expect(opened.last.uid, 'mum');
      final shown = await answer(tester, 1);
      expect(shownPets(tester), same(shown.pets));
    });

    testWidgets('back in the household shown before the next one opens, it stays the current one', (
      tester,
    ) async {
      await pumpSession(tester);
      await send(tester, sam);
      await list(tester, [home, mum]);
      final shown = await answer(tester, 0);

      await list(tester, [mum]);
      await list(tester, [home, mum]);
      await answer(tester, 1);

      expect(shownPets(tester), same(shown.pets));
      expect(await phone.settings.currentHouseholdId(), 'home');
    });

    testWidgets('a household that finishes opening once the app is gone does nothing', (
      tester,
    ) async {
      await pumpSession(tester);
      await send(tester, sam);
      await list(tester, [home]);

      await tester.pumpWidget(const SizedBox());
      await answer(tester, 0);

      expect(accounts.person.hasListener, isFalse);
      expect(households.followed.single.hasListener, isFalse);
    });

    /// Expects the failure reported as [what], without the read's own error.
    void expectReported(WidgetTester tester, String what) => expect(
      tester.takeException(),
      isA<StateError>().having((e) => e.message, 'message', '$what failed'),
    );

    final readError = Exception('reading people/sam failed for Sam');

    final failures = <String, Future<void> Function(WidgetTester)>{
      'Reading who is signed in': (tester) async => accounts.person.addError(readError),
      'Reading the households': (tester) async {
        await send(tester, sam);
        households.followed.single.addError(readError);
      },
      'Opening the household': (tester) async {
        await send(tester, sam);
        await list(tester, [home]);
        opened.single.log.completeError(readError);
      },
    };
    for (final MapEntry(key: what, value: fail) in failures.entries) {
      testWidgets('$what fails before anything is shown → a message, and it is reported', (
        tester,
      ) async {
        await pumpSession(tester);

        await fail(tester);
        await tester.pumpAndSettle();

        expectReported(tester, what);
        expect(find.text(App.loadFailed), findsOneWidget);
      });
    }

    testWidgets('a failure once a household is shown keeps it', (tester) async {
      await pumpSession(tester);
      await send(tester, sam);
      await list(tester, [home]);
      final shown = await answer(tester, 0);

      households.followed.single.addError(readError);
      await tester.pumpAndSettle();

      expectReported(tester, 'Reading the households');
      expect(shownPets(tester), same(shown.pets));
    });

    testWidgets("signing in when the household can't open keeps the phone's log", (tester) async {
      await pumpSession(tester);
      await send(tester, null);
      await send(tester, sam);
      await list(tester, [home]);

      opened.single.log.completeError(readError);
      await tester.pumpAndSettle();

      expectReported(tester, 'Opening the household');
      expect(shownPets(tester), same(phone.pets));
    });

    testWidgets('after a failure, someone else signing in waits for their household', (
      tester,
    ) async {
      await pumpSession(tester);
      await send(tester, sam);
      await list(tester, [home]);
      await answer(tester, 0);
      households.followed.single.addError(readError);
      await tester.pumpAndSettle();
      expectReported(tester, 'Reading the households');

      await send(tester, const Person(uid: 'mum', displayName: 'Mum'));

      expect(find.text(App.loadFailed), findsNothing);
    });

    testWidgets("no longer in the open household, it is hidden even if the next one can't open", (
      tester,
    ) async {
      await pumpSession(tester);
      await send(tester, sam);
      await list(tester, [home, mum]);
      await answer(tester, 0);

      await list(tester, [mum]);
      opened.last.log.completeError(readError);
      await tester.pumpAndSettle();

      expectReported(tester, 'Opening the household');
      expect(find.text('log'), findsNothing);
      expect(find.text(App.loadFailed), findsOneWidget);
    });

    testWidgets('a household that fails to open after someone else signed in is ignored', (
      tester,
    ) async {
      await pumpSession(tester);
      await send(tester, sam);
      await list(tester, [home]);
      await send(tester, const Person(uid: 'mum', displayName: 'Mum'));

      opened.single.log.completeError(readError);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text(App.loadFailed), findsNothing);
    });

    testWidgets('a household that fails to open once the app is gone is only reported', (
      tester,
    ) async {
      await pumpSession(tester);
      await send(tester, sam);
      await list(tester, [home]);

      await tester.pumpWidget(const SizedBox());
      opened.single.log.completeError(readError);
      await tester.pumpAndSettle();

      expectReported(tester, 'Opening the household');
    });

    group("the phone's records", () {
      bool asks(WidgetTester tester) => AppScope.of(tester.element(find.text('log'))).asksToBring;

      setUp(() => phoneHasRecords = () async => true);

      testWidgets('002-EC-06: are asked about when a household opens at start-up', (tester) async {
        await pumpSession(tester);
        await send(tester, sam);
        await list(tester, [home]);
        await answer(tester, 0);

        expect(asks(tester), isTrue);
      });

      testWidgets('002-EC-06: are asked about at each sign-in, and not while signed out', (
        tester,
      ) async {
        await pumpSession(tester);
        for (var signIn = 0; signIn < 2; signIn++) {
          await send(tester, null);
          expect(asks(tester), isFalse);

          await send(tester, sam);
          await list(tester, [home]);
          await answer(tester, signIn);
          expect(asks(tester), isTrue);
        }
      });

      testWidgets('are not asked about when there are none', (tester) async {
        phoneHasRecords = () async => false;
        await pumpSession(tester);
        await send(tester, sam);
        await list(tester, [home]);
        await answer(tester, 0);

        expect(asks(tester), isFalse);
      });

      testWidgets('are not asked about for a household started since signing in', (tester) async {
        await pumpSession(tester);
        await send(tester, sam);
        await list(tester, []);
        await list(tester, [home]);
        await answer(tester, 0);

        expect(asks(tester), isFalse);
      });

      testWidgets('that cannot be read are reported, and the household opens', (tester) async {
        phoneHasRecords = () => Future.error(readError);
        await pumpSession(tester);
        await send(tester, sam);
        await list(tester, [home]);
        await answer(tester, 0);

        expectReported(tester, 'Reading the records on the phone');
        expect(asks(tester), isFalse);
      });

      testWidgets('are there for the app to ask about, a failed read counting as none', (
        tester,
      ) async {
        await pumpSession(tester);
        await send(tester, null);
        final scope = AppScope.of(tester.element(find.text('log')));

        expect(await scope.phoneHasRecords!(), isTrue);

        phoneHasRecords = () => Future.error(readError);
        expect(await scope.phoneHasRecords!(), isFalse);
        expectReported(tester, 'Reading the records on the phone');
      });
    });

    group('a household asked for', () {
      void ask(WidgetTester tester, String id) =>
          AppScope.of(tester.element(find.text('log'))).showHousehold!(id);

      Future<LogRepositories> openHome(WidgetTester tester) async {
        await pumpSession(tester);
        await send(tester, sam);
        await list(tester, [home, mum]);
        return answer(tester, 0);
      }

      testWidgets('opens in place of the one shown, and becomes the current one', (tester) async {
        await openHome(tester);

        ask(tester, 'mum');
        await tester.pumpAndSettle();
        expect(opened.last.id, 'mum');
        final shown = await answer(tester, 1);

        expect(shownPets(tester), same(shown.pets));
        expect(await phone.settings.currentHouseholdId(), 'mum');
      });

      testWidgets('that is not listed yet opens once it is', (tester) async {
        final shown = await openHome(tester);

        ask(tester, 'new');
        await tester.pumpAndSettle();
        expect(shownPets(tester), same(shown.pets));

        await list(tester, [home, mum, const Household(id: 'new', name: 'New', ownerId: 'sam')]);
        expect(opened.last.id, 'new');
      });

      testWidgets('that is the one shown stays open', (tester) async {
        await openHome(tester);

        ask(tester, 'home');
        await tester.pumpAndSettle();

        expect(opened, hasLength(1));
      });

      testWidgets('that fails to open leaves the one shown, which later changes keep', (
        tester,
      ) async {
        final shown = await openHome(tester);
        ask(tester, 'mum');
        await tester.pumpAndSettle();

        opened.last.log.completeError(readError);
        await tester.pumpAndSettle();
        expectReported(tester, 'Opening the household');
        expect(shownPets(tester), same(shown.pets));

        await list(tester, [home, const Household(id: 'mum', name: 'Mo', ownerId: 'mum')]);
        expect(opened, hasLength(2));
      });

      testWidgets('is forgotten once the person signs out', (tester) async {
        await openHome(tester);
        ask(tester, 'new');

        await send(tester, null);
        await send(tester, sam);
        await list(tester, [home, const Household(id: 'new', name: 'New', ownerId: 'sam')]);

        expect(opened.last.id, 'home');
      });
    });

    group('an unfinished move', () {
      const moving = 'Moving your pets and events…';

      setUp(() => phone.settings.setMovingToHousehold('mum', samePets: {'a': 'b'}));

      /// Ends the move at [index] as the household repository does.
      Future<void> finish(WidgetTester tester, int index) async {
        await phone.settings.clearMovingToHousehold();
        households.moves[index].done.complete();
        await tester.pumpAndSettle();
      }

      testWidgets('002-SC-004: is finished at start-up before the household opens', (tester) async {
        await pumpSession(tester);
        await send(tester, sam);

        await list(tester, [home, mum]);

        expect(households.moves.single.id, 'mum');
        expect(find.text(moving), findsOneWidget);
        expect(opened, isEmpty);

        await finish(tester, 0);
        expect(opened.single.id, 'home');
        final shown = await answer(tester, 0);
        expect(shownPets(tester), same(shown.pets));
      });

      testWidgets('002-SC-004: failing at start-up, runs again on "Try again"', (tester) async {
        await pumpSession(tester);
        await send(tester, sam);
        await list(tester, [mum]);

        households.moves.single.done.completeError(readError);
        await tester.pumpAndSettle();
        expectReported(tester, 'Moving the records');
        expect(opened, isEmpty);

        await tester.tap(find.text('Try again'));
        await tester.pump();
        expect(households.moves.map((move) => move.id), ['mum', 'mum']);
        await finish(tester, 1);
        expect(opened.single.id, 'mum');
      });

      testWidgets('carries on when the households change, then opens one still there', (
        tester,
      ) async {
        await pumpSession(tester);
        await send(tester, sam);
        await list(tester, [home, mum]);

        await list(tester, [mum]);
        await finish(tester, 0);

        expect(households.moves, hasLength(1));
        expect(opened.single.id, 'mum');
      });

      testWidgets('002-SC-004: into a household the person is not in is dropped, and theirs '
          'opens', (tester) async {
        await pumpSession(tester);
        await send(tester, sam);

        await list(tester, [home]);

        expect(households.moves, isEmpty);
        expect(await phone.settings.movingToHousehold(), isNull);
        expect(await phone.settings.movingSamePets(), isEmpty);
        expect(opened.single.id, 'home');
      });

      testWidgets('002-SC-004: is dropped when the person is in no household', (tester) async {
        await pumpSession(tester);
        await send(tester, sam);

        await list(tester, []);

        expect(await phone.settings.movingToHousehold(), isNull);
        expect(shownPets(tester), same(phone.pets));
      });

      testWidgets('is dropped once the person is out of its household, even if the next '
          "one can't open", (tester) async {
        await pumpSession(tester);
        await send(tester, sam);
        await list(tester, [home, mum]);

        await list(tester, [home]);
        opened.single.log.completeError(readError);
        await tester.pumpAndSettle();

        expectReported(tester, 'Opening the household');
        expect(await phone.settings.movingToHousehold(), isNull);
        expect(find.text(moving), findsNothing);
        expect(find.text(App.loadFailed), findsOneWidget);
      });

      testWidgets('002-SC-004: is finished before the next household opens, once the log shown '
          'is gone', (tester) async {
        await phone.settings.clearMovingToHousehold();
        await pumpSession(tester);
        await send(tester, sam);
        await list(tester, [home, mum]);
        await answer(tester, 0);
        await phone.settings.setMovingToHousehold('mum');
        await list(tester, [mum]);
        opened.last.log.completeError(readError);
        await tester.pumpAndSettle();
        expectReported(tester, 'Opening the household');
        expect(households.moves, isEmpty);

        await list(tester, [mum]);

        expect(households.moves.single.id, 'mum');
        expect(find.text(moving), findsOneWidget);
        expect(opened.map((household) => household.id), ['home', 'mum']);
      });

      testWidgets('is left to the screen running it while a log is shown', (tester) async {
        await pumpSession(tester);
        await send(tester, null);
        await send(tester, sam);
        await list(tester, []);
        await phone.settings.setMovingToHousehold('mum');

        await list(tester, [home]);

        expect(opened.single.id, 'home');
        expect(households.moves, isEmpty);
        expect(await phone.settings.movingToHousehold(), 'mum');
      });

      testWidgets('002-SC-004: is finished at sign-in before the household opens, in place of the '
          'phone log', (tester) async {
        phoneHasRecords = () async => true;
        await pumpSession(tester);
        await send(tester, null);
        expect(shownPets(tester), same(phone.pets));

        await send(tester, sam);
        await list(tester, [home, mum]);
        expect(households.moves.single.id, 'mum');
        expect(find.text(moving), findsOneWidget);
        expect(find.text('log'), findsNothing);
        expect(opened, isEmpty);

        await finish(tester, 0);
        expect(opened.single.id, 'home');
      });

      testWidgets('is still moving while batches keep arriving', (tester) async {
        await pumpSession(tester);
        await send(tester, sam);
        await list(tester, [mum]);
        await tester.pump(const Duration(seconds: 20));

        households.moves.single.progress!();
        await tester.pump(const Duration(seconds: 20));

        expect(find.text(moving), findsOneWidget);
        expect(find.text('Try again'), findsNothing);
      });

      testWidgets('002-SC-004: finishing as the person leaves its household opens one they are '
          'still in', (tester) async {
        await phone.settings.setCurrentHouseholdId('mum');
        await pumpSession(tester);
        await send(tester, sam);
        await list(tester, [home, mum]);

        await phone.settings.clearMovingToHousehold();
        households.followed.last.add([home]);
        households.moves.single.done.complete();
        await tester.pumpAndSettle();

        expect(opened.map((asked) => asked.id), everyElement('home'));
        await answer(tester, opened.length - 1);
        expect(await phone.settings.currentHouseholdId(), 'home');
      });

      testWidgets('finishing as the person signs out shows the phone log', (tester) async {
        await pumpSession(tester);
        await send(tester, sam);
        await list(tester, [mum]);

        accounts.person.add(null);
        households.moves.single.done.complete();
        await tester.pumpAndSettle();

        expect(opened, isEmpty);
        expect(shownPets(tester), same(phone.pets));
      });

      testWidgets('keeps showing when the households then fail to be read', (tester) async {
        await pumpSession(tester);
        await send(tester, sam);
        await list(tester, [mum]);

        households.followed.single.addError(readError);
        await tester.pumpAndSettle();

        expectReported(tester, 'Reading the households');
        expect(find.text(moving), findsOneWidget);
        await finish(tester, 0);
        expect(opened.single.id, 'mum');
      });

      testWidgets('is hidden from someone else who signs in', (tester) async {
        await pumpSession(tester);
        await send(tester, sam);
        await list(tester, [mum]);

        await send(tester, const Person(uid: 'mum', displayName: 'Mum'));

        expect(find.text(moving), findsNothing);
      });

      testWidgets('is hidden once the person signs out', (tester) async {
        await pumpSession(tester);
        await send(tester, sam);
        await list(tester, [mum]);

        await send(tester, null);

        expect(find.text(moving), findsNothing);
        expect(shownPets(tester), same(phone.pets));
      });

      group('still being read from the phone', () {
        late _SlowSettings settings;

        Future<void> start(WidgetTester tester) async {
          settings = _SlowSettings(phone.settings);
          await pumpSession(tester, settings: settings);
          await send(tester, sam);
        }

        testWidgets('is kept when its household is listed meanwhile', (tester) async {
          await start(tester);
          await list(tester, [home]);
          await list(tester, [mum]);

          settings.read.complete();
          await tester.pumpAndSettle();

          expect(households.moves.single.id, 'mum');
          expect(await phone.settings.movingToHousehold(), 'mum');
        });

        testWidgets('a household listed meanwhile opens after an empty list', (tester) async {
          await phone.settings.clearMovingToHousehold();
          await start(tester);
          await list(tester, []);
          await list(tester, [home]);

          settings.read.complete();
          await tester.pumpAndSettle();
          final shown = await answer(tester, 0);

          expect(shownPets(tester), same(shown.pets));
        });

        testWidgets('is left alone once the app is gone', (tester) async {
          await start(tester);
          await list(tester, [mum]);
          await tester.pumpWidget(const SizedBox());

          settings.read.complete();
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(households.moves, isEmpty);
          expect(await phone.settings.movingToHousehold(), 'mum');
        });
      });
    });
  });
}
