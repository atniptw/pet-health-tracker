import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/household/account_repository.dart';
import 'package:pet_health_tracker/ui/account/sign_in_screen.dart';
import 'package:pet_health_tracker/ui/account/your_name_screen.dart';
import 'package:pet_health_tracker/ui/invite/scan_screen.dart';

import '../../support/household_app.dart';
import '../../support/screen_checks.dart';
import '../../support/test_app.dart';

void main() {
  late TestApp phone;

  setUp(() async {
    phone = await openTestApp();
  });

  final google = find.widgetWithText(FilledButton, 'Continue with Google');
  final apple = find.widgetWithText(FilledButton, 'Continue with Apple');
  final start = find.widgetWithText(FilledButton, 'Start a household');
  final join = find.widgetWithText(FilledButton, 'Join a household');
  const offline = 'You need to be online to sign in';

  /// Opens Sign in over a screen saying "log", with [sheet] as Google's.
  Future<HouseholdApp> openSignIn(WidgetTester tester, {SignInSheet? sheet}) async {
    final app = HouseholdApp(phone, google: sheet);
    await tester.pumpWidget(
      app.wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => const SignInScreen())),
            child: const Text('log'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('log'));
    await tester.pumpAndSettle();
    return app;
  }

  bool enabled(WidgetTester tester, Finder button) =>
      tester.widget<FilledButton>(button).onPressed != null;

  testWidgets('says what signing in is for', (tester) async {
    await openSignIn(tester);

    expect(
      find.text('Sign in so the people you live with can see and log for the same pets.'),
      findsOneWidget,
    );
  });

  testWidgets('002-FR-001: offers Google on both platforms, and Apple on iOS only', (tester) async {
    await openSignIn(tester);

    expect(google, findsOneWidget);
    expect(apple, defaultTargetPlatform == TargetPlatform.iOS ? findsOneWidget : findsNothing);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS, TargetPlatform.android}));

  testWidgets('002-FR-001: "Continue with Apple" signs in through the Apple sheet', (tester) async {
    final app = await openSignIn(tester, sheet: () async => fail('opened the Google sheet'));

    await tester.tap(apple);
    await tester.pumpAndSettle();

    expect(app.auth.currentUser?.uid, 'sam');
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('002-FR-012: a first sign-in offers "Start a household", which asks for the name '
      'first, then starts it', (tester) async {
    final app = await openSignIn(tester);

    await tester.tap(google);
    await tester.pumpAndSettle();
    expect(google, findsNothing);
    await expectAccessible(tester);

    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(find.byType(YourNameScreen), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('log'), findsOneWidget);
    expect((await app.firestore.collection('households').get()).docs, hasLength(1));
  });

  testWidgets('002-US2-S1: a first sign-in offers "Join a household", which asks for the name '
      'first, then scans a code', (tester) async {
    final app = await openSignIn(tester);
    expect(join, findsNothing);
    await tester.tap(google);
    await tester.pumpAndSettle();

    await tester.tap(join);
    await tester.pumpAndSettle();
    expect(find.byType(YourNameScreen), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.byType(ScanScreen), findsOneWidget);
    expect((await app.firestore.collection('households').get()).docs, isEmpty);
  });

  testWidgets('a later sign-in closes the screen', (tester) async {
    final app = await openSignIn(tester);
    await app.addHousehold('home', name: 'Home', petName: 'Mia');

    await tester.tap(google);
    await tester.pumpAndSettle();

    expect(find.byType(SignInScreen), findsNothing);
    expect(find.text('log'), findsOneWidget);
  });

  testWidgets('002-FR-001: closing the sheet stays put, and signing in works again', (
    tester,
  ) async {
    final sheet = Completer<UserCredential?>();
    await openSignIn(tester, sheet: () => sheet.future);

    await tester.tap(google);
    await tester.pump();
    expect(enabled(tester, google), isFalse);

    sheet.complete(null);
    await tester.pumpAndSettle();

    expect(enabled(tester, google), isTrue);
    expect(find.text(offline), findsNothing);
    expect(start, findsNothing);
  });

  testWidgets('no connection → says so until the next try', (tester) async {
    final second = Completer<UserCredential?>();
    final sheets = [
      () async => throw FirebaseAuthException(code: 'network-request-failed'),
      () => second.future,
    ];
    await openSignIn(tester, sheet: () => sheets.removeAt(0)());

    await tester.tap(google);
    await tester.pumpAndSettle();
    expect(find.text(offline), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectAccessible(tester);

    await tester.tap(google);
    await tester.pump();
    expect(find.text(offline), findsNothing);

    second.complete(null);
    await tester.pumpAndSettle();
    expect(find.text(offline), findsNothing);
  });

  testWidgets("another failure is reported without the account's details, and signing in works "
      'again', (tester) async {
    await openSignIn(
      tester,
      sheet: () async => throw FirebaseAuthException(code: 'failed', email: 'sam@example.com'),
    );

    await tester.tap(google);
    await tester.pumpAndSettle();

    expect(
      tester.takeException(),
      isA<StateError>().having((e) => e.message, 'message', 'Signing in failed'),
    );
    expect(find.text(offline), findsNothing);
    expect(enabled(tester, google), isTrue);
  });

  for (final (end, sheet) in [
    (
      'signs in',
      (Completer<UserCredential?> done, HouseholdApp app) async {
        done.complete(await app.signInSheet());
      },
    ),
    (
      'fails',
      (Completer<UserCredential?> done, HouseholdApp app) async {
        done.completeError(FirebaseAuthException(code: 'network-request-failed'));
      },
    ),
  ]) {
    testWidgets('a sheet that $end after the screen was left does nothing there', (tester) async {
      final done = Completer<UserCredential?>();
      final app = await openSignIn(tester, sheet: () => done.future);
      await tester.tap(google);
      await tester.pump();
      await tester.pageBack();
      await tester.pumpAndSettle();

      await sheet(done, app);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('log'), findsOneWidget);
    });
  }

  testWidgets('a later sign-in that finishes as the screen closes leaves the one below', (
    tester,
  ) async {
    final done = Completer<UserCredential?>();
    final app = await openSignIn(tester, sheet: () => done.future);
    await app.addHousehold('home', name: 'Home', petName: 'Mia');
    await tester.tap(google);
    await tester.pump();

    await tester.pageBack();
    await tester.pump();
    done.complete(await app.signInSheet());
    await tester.pump();
    expect(find.byType(SignInScreen), findsOneWidget);
    await tester.pumpAndSettle();

    expect(find.text('log'), findsOneWidget);
  });
}
