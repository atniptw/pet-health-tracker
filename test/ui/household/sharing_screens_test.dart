import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/pet.dart';
import 'package:pet_health_tracker/ui/account/account_screen.dart';
import 'package:pet_health_tracker/ui/account/sign_in_screen.dart';
import 'package:pet_health_tracker/ui/account/your_name_screen.dart';
import 'package:pet_health_tracker/ui/household/household_screen.dart';
import 'package:pet_health_tracker/ui/household/start_household_screen.dart';
import 'package:pet_health_tracker/ui/invite/scan_screen.dart';
import 'package:pet_health_tracker/ui/log/log_screen.dart';
import 'package:pet_health_tracker/ui/pets/first_pet_screen.dart';

import '../../support/household_app.dart';
import '../../support/screen_checks.dart';
import '../../support/test_app.dart';

void main() {
  late TestApp phone;
  late HouseholdApp app;

  setUp(() async {
    phone = await openTestApp();
    app = HouseholdApp(phone);
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(app.whole());
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  final menu = find.byTooltip('Menu');

  /// Signs Sam in, in no household.
  Future<void> signIn() => app.accounts.signIn(SignInMethod.google);

  /// The labels in Log's menu, once opened.
  List<String?> items(WidgetTester tester) => [
    for (final item in tester.widgetList<PopupMenuItem<void>>(find.byType(PopupMenuItem<void>)))
      (item.child! as Text).data,
  ];

  group("in Log's menu", () {
    setUp(() => phone.pets.add(name: 'Rex', species: Species.dog));

    testWidgets('002-US1-S1: signed out, "Share with others" opens Sign in', (tester) async {
      await open(tester);

      await tap(tester, menu);
      expect(items(tester), ['Pets', 'My event types', 'Share with others']);

      await tap(tester, find.text('Share with others'));
      expect(find.byType(SignInScreen), findsOneWidget);
    });

    testWidgets('002-US1-S3: in a household, "Household" and "Account" open theirs', (
      tester,
    ) async {
      await app.addHousehold('home', name: 'Home', petName: 'Mia');
      await signIn();
      await open(tester);
      await tap(tester, find.byType(BackButton)); // Bring records, for Rex.

      await tap(tester, menu);
      expect(items(tester), ['Pets', 'My event types', 'Household', 'Account']);
      await tap(tester, find.text('Household'));
      expect(tester.widget<HouseholdScreen>(find.byType(HouseholdScreen)).householdId, 'home');
      await tap(tester, find.byType(BackButton));

      await tap(tester, menu);
      await tap(tester, find.text('Account'));
      expect(find.byType(AccountScreen), findsOneWidget);
    });

    testWidgets('002-US1-S1: signed in with no household yet, the phone log stays, and "Start a '
        'household" asks for the name, then moves its records', (tester) async {
      await signIn();
      await open(tester);
      expect(find.byType(LogScreen), findsOneWidget);
      expect(find.widgetWithText(ListView, 'Rex'), findsOneWidget);

      await tap(tester, menu);
      expect(items(tester), [
        'Pets',
        'My event types',
        'Start a household',
        'Join a household',
        'Account',
      ]);
      await tap(tester, find.text('Start a household'));
      expect(find.byType(YourNameScreen), findsOneWidget);
      await tap(tester, find.text('Continue'));

      expect(find.widgetWithText(AppBar, "Sam's household"), findsOneWidget);
      expect(find.widgetWithText(ListView, 'Rex'), findsOneWidget);
    });

    testWidgets('002-US2-S1: signed in with no household yet, "Join a household" asks for the '
        'name, then scans a code', (tester) async {
      await signIn();
      await open(tester);

      await tap(tester, menu);
      await tap(tester, find.text('Join a household'));
      expect(find.byType(YourNameScreen), findsOneWidget);
      await tap(tester, find.text('Continue'));

      expect(find.byType(ScanScreen), findsOneWidget);
    });

    testWidgets('002-SC-004: a household that opened while the name was typed is not followed by '
        'a second one', (tester) async {
      await signIn();
      await open(tester);
      await tap(tester, menu);
      await tap(tester, find.text('Start a household'));

      await app.households.create();
      await tester.pumpAndSettle();
      await tap(tester, find.text('Continue'));

      expect(find.byType(StartHouseholdScreen), findsNothing);
      expect(find.byType(YourNameScreen), findsNothing);
      expect((await app.firestore.collection('households').get()).docs, hasLength(1));
    });
  });

  testWidgets('002-SC-004: a household created but not yet open is carried on with, not followed '
      'by a second one', (tester) async {
    await phone.pets.add(name: 'Rex', species: Species.dog);
    await signIn();
    await open(tester);
    final opening = Completer<void>();
    app.mayOpen = opening.future;
    await tap(tester, menu);
    await tap(tester, find.text('Start a household'));
    await app.households.create();
    await tester.pumpAndSettle();

    await tap(tester, find.text('Continue'));
    opening.complete();
    await tester.pumpAndSettle();

    final household = (await app.firestore.collection('households').get()).docs.single;
    final pets = await app.firestore.collection('households/${household.id}/pets').get();
    expect(pets.docs, hasLength(1));
    expect(find.widgetWithText(ListView, 'Rex'), findsOneWidget);
  });

  testWidgets('a household renamed while Log is open keeps the screen', (tester) async {
    await app.addHousehold('home', name: 'Home', petName: 'Mia');
    await signIn();
    await open(tester);
    final log = tester.state(find.byType(LogScreen));

    await app.households.rename('home', 'The Smiths');
    await tester.pumpAndSettle();

    expect(find.widgetWithText(AppBar, 'The Smiths'), findsOneWidget);
    expect(tester.state(find.byType(LogScreen)), same(log));
  });

  group('on "Add your first pet"', () {
    testWidgets('002-US1-S2: signed out, "Share with others" opens Sign in', (tester) async {
      await open(tester);
      expect(find.byType(FirstPetScreen), findsOneWidget);
      await expectAccessible(tester);

      await tap(tester, find.widgetWithText(TextButton, 'Share with others'));

      expect(find.byType(SignInScreen), findsOneWidget);
    });

    testWidgets('002-US1-S2: signed in with no household yet, offers "Start a household", '
        '"Join a household" and "Account"', (tester) async {
      await signIn();
      await open(tester);

      expect(find.widgetWithText(TextButton, 'Share with others'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Join a household'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Account'), findsOneWidget);
      await expectAccessible(tester);
      await tap(tester, find.widgetWithText(TextButton, 'Start a household'));
      await tap(tester, find.text('Continue'));

      expect(find.byType(FirstPetScreen), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Household'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Account'), findsOneWidget);
      await expectAccessible(tester);
    });
  });

  testWidgets('002-US1-S2: signing in changes what the screen shown offers', (tester) async {
    await open(tester);

    await signIn();
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextButton, 'Share with others'), findsNothing);
    expect(find.widgetWithText(TextButton, 'Start a household'), findsOneWidget);
  });

  testWidgets('where signing in is not offered, neither is sharing', (tester) async {
    await tester.pumpWidget(phone.whole());
    await tester.pumpAndSettle();

    expect(find.byType(FirstPetScreen), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
  });
}
