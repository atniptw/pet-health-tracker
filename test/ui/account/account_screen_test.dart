import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/ui/account/account_screen.dart';
import 'package:pet_health_tracker/ui/app_scope.dart';

import '../../support/screen_checks.dart';
import '../../support/test_app.dart';

/// An account with [unsent] changes, whose signing out ends as the test says.
class _Accounts implements AccountRepository {
  int unsent = 0;
  Object? countError;

  /// Completes when the changes may be counted.
  Future<void>? mayCount;
  final signOuts = <Completer<void>>[];

  @override
  Future<int> unsentChanges() async {
    await mayCount;
    return countError == null ? unsent : throw countError!;
  }

  @override
  Future<void> signOut() {
    signOuts.add(Completer());
    return signOuts.last.future;
  }

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  late TestApp phone;
  late _Accounts accounts;

  setUp(() async {
    phone = await openTestApp();
    accounts = _Accounts();
  });

  final signOut = find.widgetWithText(FilledButton, 'Sign out');
  const warning = "2 changes haven't been sent yet and will be lost if you sign out now.";

  Future<void> openAccount(WidgetTester tester) async {
    await tester.pumpWidget(
      AppScope(
        pets: phone.pets,
        eventTypes: phone.eventTypes,
        events: phone.events,
        accounts: accounts,
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => const AccountScreen())),
              child: const Text('log'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('log'));
    await tester.pumpAndSettle();
  }

  bool enabled(WidgetTester tester) => tester.widget<FilledButton>(signOut).onPressed != null;

  void expectReported(WidgetTester tester) => expect(
    tester.takeException(),
    isA<StateError>().having((e) => e.message, 'message', 'Signing out failed'),
  );

  testWidgets('002-EC-10: "Sign out" signs out, then shows the first screen', (tester) async {
    await openAccount(tester);
    await expectAccessible(tester);

    await tester.tap(signOut);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(enabled(tester), isFalse);

    accounts.signOuts.single.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AccountScreen), findsNothing);
    expect(find.text('log'), findsOneWidget);
  });

  testWidgets('002-EC-11: with unsent changes, says how many would be lost, and "Sign out anyway" '
      'signs out', (tester) async {
    accounts.unsent = 2;
    await openAccount(tester);

    await tester.tap(signOut);
    await tester.pumpAndSettle();
    expect(find.text(warning), findsOneWidget);
    expect(accounts.signOuts, isEmpty);
    await expectAccessible(tester);

    await tester.tap(find.text('Sign out anyway'));
    await tester.pumpAndSettle();
    accounts.signOuts.single.complete();
    await tester.pumpAndSettle();
    expect(find.text('log'), findsOneWidget);
  });

  for (final (how, dismiss) in [
    ('"Cancel"', (WidgetTester tester) => tester.tap(find.text('Cancel'))),
    ('tapping outside', (WidgetTester tester) => tester.tapAt(const Offset(5, 5))),
  ]) {
    testWidgets('002-EC-11: $how stays signed in', (tester) async {
      accounts.unsent = 2;
      await openAccount(tester);
      await tester.tap(signOut);
      await tester.pumpAndSettle();

      await dismiss(tester);
      await tester.pumpAndSettle();

      expect(accounts.signOuts, isEmpty);
      expect(find.byType(AccountScreen), findsOneWidget);
      expect(enabled(tester), isTrue);
    });
  }

  testWidgets("changes that can't be counted are reported, and nobody is signed out", (
    tester,
  ) async {
    accounts.countError = Exception('Max refused');
    await openAccount(tester);

    await tester.tap(signOut);
    await tester.pumpAndSettle();

    expectReported(tester);
    expect(accounts.signOuts, isEmpty);
    expect(enabled(tester), isTrue);
  });

  testWidgets('signing out that fails is reported, and can be tried again', (tester) async {
    await openAccount(tester);
    await tester.tap(signOut);
    await tester.pumpAndSettle();

    accounts.signOuts.single.completeError(Exception('refused'));
    await tester.pumpAndSettle();

    expectReported(tester);
    expect(find.byType(AccountScreen), findsOneWidget);
    expect(enabled(tester), isTrue);
  });

  for (final unsent in [0, 2]) {
    testWidgets('leaving while $unsent unsent changes are counted stays signed in', (tester) async {
      final counting = Completer<void>();
      accounts
        ..unsent = unsent
        ..mayCount = counting.future;
      await openAccount(tester);
      await tester.tap(signOut);
      await tester.pump();
      await tester.pageBack();
      await tester.pumpAndSettle();

      counting.complete();
      await tester.pumpAndSettle();

      expect(accounts.signOuts, isEmpty);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('log'), findsOneWidget);
    });
  }

  testWidgets('signing out that ends after the screen was left does nothing there', (tester) async {
    await openAccount(tester);
    await tester.tap(signOut);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    accounts.signOuts.single.complete();
    await tester.pumpAndSettle();

    expect(find.text('log'), findsOneWidget);
  });
}
