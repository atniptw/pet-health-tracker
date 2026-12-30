import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/household/household_log.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/household.dart';
import 'package:pet_health_tracker/ui/account/your_name_screen.dart';
import 'package:pet_health_tracker/ui/app_scope.dart';
import 'package:pet_health_tracker/ui/history/event_tile.dart';
import 'package:pet_health_tracker/ui/household/households_screen.dart';
import 'package:pet_health_tracker/ui/invite/join_screen.dart';
import 'package:pet_health_tracker/ui/invite/scan_screen.dart';
import 'package:pet_health_tracker/ui/log/log_screen.dart';
import 'package:pet_health_tracker/ui/pets/first_pet_screen.dart';

import '../../support/household_app.dart';
import '../../support/robot.dart';
import '../../support/screen_checks.dart';
import '../../support/test_app.dart';

/// The person's households, as the test sends them.
class _Households implements HouseholdRepository {
  final mine = StreamController<List<Household>>();

  /// A new stream per call, so a restarted one shows.
  @override
  Stream<List<Household>> watchMine() => mine.stream.map((sent) => sent);

  void close() => unawaited(mine.close());

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  late TestApp phone;

  setUp(() async => phone = await openTestApp());

  final joinOne = find.widgetWithText(FilledButton, 'Join a household');
  final startOne = find.widgetWithText(FilledButton, 'Start a household');
  final none = find.text("You're not in a household. Start one or join one.");

  Finder title(String name) => find.widgetWithText(AppBar, name);
  Finder row(String name) => find.widgetWithText(ListTile, name);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('in the app', () {
    late HouseholdApp app;

    setUp(() async {
      app = HouseholdApp(phone);
      await app.addHousehold('mum', name: 'Mum', petName: 'Bo');
      await app.addHousehold('home', name: 'Home', petName: 'Mia');
      await app.accounts.signIn(SignInMethod.google);
    });

    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(app.whole());
      await tester.pumpAndSettle();
    }

    /// Logs a new type named [typeName] for the household's pet.
    Future<void> log(String householdId, String typeName) async {
      final log = await openHouseholdLog(
        app.firestore,
        phone.settings,
        phone.clock,
        phone.ids,
        householdId: householdId,
        uid: 'sam',
      );
      final pets = await app.firestore.collection('households/$householdId/pets').get();
      await log.events.log(
        petId: pets.docs.single.id,
        type: NewTypeName(typeName),
        occurredAt: phone.clock(),
      );
    }

    testWidgets("002-FR-018: the household's name in Log's app bar opens the person's households, "
        'by name with the current one marked', (tester) async {
      await open(tester);
      await expectAccessible(tester);

      await tap(tester, find.widgetWithText(TextButton, 'Home'));

      expect(find.byType(HouseholdsScreen), findsOneWidget);
      final rows = tester.widgetList<ListTile>(find.byType(ListTile));
      expect([for (final row in rows) (row.title! as Text).data], ['Home', 'Mum']);
      expect(tester.getSemantics(row('Home')).label, 'Home\nCurrent household');
      expect(tester.getSemantics(row('Mum')).label, 'Mum');
      expect(joinOne, findsOneWidget);
      expect(startOne, findsNothing);
      expect(none, findsNothing);
      await expectAccessible(tester);
    });

    testWidgets("002-EC-07 002-FR-018: each household's pets, events and types show only while it "
        'is the current one', (tester) async {
      await log('home', 'Ear shaking');
      await log('mum', 'Paw licking');
      await open(tester);

      Future<void> expectOnly(String pet, String type, {required String not}) async {
        final (otherPet, otherType) = pet == 'Mia' ? ('Bo', 'Paw licking') : ('Mia', 'Ear shaking');
        expect(title(not), findsNothing);
        expect(find.widgetWithText(ListView, pet), findsOneWidget);
        expect(find.text(otherPet), findsNothing);
        expect(find.text(type), findsOneWidget);
        expect(find.text(otherType), findsNothing);
        await Robot(tester).openHistory(pet);
        expect(find.byType(EventTile), findsOneWidget);
        expect(
          find.descendant(of: find.byType(EventTile), matching: find.text(type)),
          findsOneWidget,
        );
        await tap(tester, find.byType(BackButton));
      }

      await expectOnly('Mia', 'Ear shaking', not: 'Mum');

      await tap(tester, find.widgetWithText(TextButton, 'Home'));
      await tap(tester, row('Mum'));

      expect(find.byType(HouseholdsScreen), findsNothing);
      expect(title('Mum'), findsOneWidget);
      await expectOnly('Bo', 'Paw licking', not: 'Home');
      expect(await phone.settings.currentHouseholdId(), 'mum');
    });

    testWidgets('002-FR-018: in a household with no pets, its name shows over "Add your first pet" '
        'and opens the households', (tester) async {
      await app.firestore.doc('households/barn').set({'name': 'Barn', 'ownerId': 'sam'});
      await app.firestore.doc('people/sam').update({
        'households': FieldValue.arrayUnion(['barn']),
      });
      await phone.settings.setCurrentHouseholdId('barn');
      await open(tester);

      expect(find.byType(FirstPetScreen), findsOneWidget);
      expect(title('Barn'), findsOneWidget);
      expect(find.text('Add your first pet'), findsOneWidget);
      expect(title('Add your first pet'), findsNothing);
      await expectAccessible(tester);

      await tap(tester, find.widgetWithText(TextButton, 'Barn'));
      await tap(tester, row('Home'));

      expect(title('Home'), findsOneWidget);
      expect(find.byType(LogScreen), findsOneWidget);
    });

    testWidgets("002-FR-018: a long name fits in Log's app bar with large text", (tester) async {
      await app.households.rename('home', 'The household of Sam and all of the cats');
      await open(tester);

      await expectAccessible(tester);
    });

    testWidgets('"Join a household" scans a code, then joins with it in place of Scan', (
      tester,
    ) async {
      await open(tester);
      await tap(tester, find.widgetWithText(TextButton, 'Home'));
      await tap(tester, joinOne);
      expect(find.byType(ScanScreen), findsOneWidget);

      const code = 'pht-join:00000000-0000-4000-8000-000000000001:AAAAAAAAAAAAAAAAAAAAAA';
      app.camera.show(code);
      await tester.pumpAndSettle();

      expect('${tester.widget<JoinScreen>(find.byType(JoinScreen)).code}', code);
      expect(find.byType(ScanScreen, skipOffstage: false), findsNothing);
      await tap(tester, find.byType(BackButton));
      expect(find.byType(HouseholdsScreen), findsOneWidget);
    });

    testWidgets('a code first seen while going back from Scan joins nothing', (tester) async {
      await open(tester);
      await tap(tester, find.widgetWithText(TextButton, 'Home'));
      await tap(tester, joinOne);

      await tester.tap(find.byType(BackButton));
      await tester.pump();
      app.camera.show('pht-join:00000000-0000-4000-8000-000000000001:AAAAAAAAAAAAAAAAAAAAAA');
      await tester.pumpAndSettle();

      expect(find.byType(JoinScreen), findsNothing);
      expect(find.byType(HouseholdsScreen), findsOneWidget);
    });
  });

  group('step by step', () {
    late _Households households;

    setUp(() {
      households = _Households();
      addTearDown(households.close);
    });

    Widget scoped(_Households households, {bool signedIn = true}) => AppScope(
      pets: phone.pets,
      eventTypes: phone.eventTypes,
      events: phone.events,
      accounts: HouseholdApp(phone).accounts,
      households: households,
      signedIn: signedIn,
      child: const MaterialApp(home: HouseholdsScreen()),
    );

    testWidgets('002-FR-018: in no household, offers to start or join one', (tester) async {
      await tester.pumpWidget(scoped(households));
      expect(none, findsNothing);

      households.mine.add(const []);
      await tester.pumpAndSettle();

      expect(none, findsOneWidget);
      expect(joinOne, findsOneWidget);
      await expectAccessible(tester);
      await tap(tester, startOne);
      expect(find.byType(YourNameScreen), findsOneWidget);
    });

    testWidgets('follows the households of other repositories, and only those', (tester) async {
      const home = Household(id: 'home', name: 'Home', ownerId: 'sam');
      const mum = Household(id: 'mum', name: 'Mum', ownerId: 'mum');
      await tester.pumpWidget(scoped(households));
      households.mine.add(const [home]);
      await tester.pumpAndSettle();
      await tester.pumpWidget(scoped(households, signedIn: false));
      await tester.pumpAndSettle();
      expect(row('Home'), findsOneWidget);

      final other = _Households();
      addTearDown(other.close);
      await tester.pumpWidget(scoped(other));
      other.mine.add(const [mum]);
      await tester.pumpAndSettle();

      expect(row('Mum'), findsOneWidget);
      expect(row('Home'), findsNothing);
    });
  });
}
