import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/person.dart';
import 'package:pet_health_tracker/ui/account/your_name_screen.dart';
import 'package:pet_health_tracker/ui/app_scope.dart';

import '../../support/screen_checks.dart';
import '../../support/test_app.dart';

/// Who is signed in and how saving their name goes, as the test says.
class _Accounts implements AccountRepository {
  final person = StreamController<Person?>();
  final renames = <String>[];
  late Completer<void> renamed;

  @override
  Stream<Person?> watchPerson() => person.stream;

  @override
  Future<void> rename(String displayName) {
    renames.add(displayName);
    renamed = Completer();
    return renamed.future;
  }

  void close() => unawaited(person.close());

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  late TestApp phone;
  late _Accounts accounts;
  late int saved;

  setUp(() async {
    phone = await openTestApp();
    accounts = _Accounts();
    addTearDown(accounts.close);
    saved = 0;
  });

  final field = find.byType(TextField);
  final next = find.widgetWithText(FilledButton, 'Continue');

  Future<void> pumpScreen(WidgetTester tester) => tester.pumpWidget(
    AppScope(
      pets: phone.pets,
      eventTypes: phone.eventTypes,
      events: phone.events,
      accounts: accounts,
      child: MaterialApp(home: YourNameScreen(onSaved: () => saved++)),
    ),
  );

  Future<void> openAsSam(WidgetTester tester) async {
    await pumpScreen(tester);
    accounts.person.add(const Person(uid: 'sam', displayName: 'Sam Smith'));
    await tester.pumpAndSettle();
  }

  String typed(WidgetTester tester) => tester.widget<TextField>(field).controller!.text;

  bool canContinue(WidgetTester tester) => tester.widget<FilledButton>(next).onPressed != null;

  void expectReported(WidgetTester tester, String what) => expect(
    tester.takeException(),
    isA<StateError>().having((e) => e.message, 'message', '$what failed'),
  );

  testWidgets("002-FR-012: asks for the name, filled in from the account once it's read", (
    tester,
  ) async {
    await pumpScreen(tester);
    expect(find.text('Your name, as the others in your household see it'), findsOneWidget);
    expect(field, findsNothing);

    accounts.person.add(null);
    accounts.person.add(const Person(uid: 'sam', displayName: 'Sam Smith'));
    await tester.pumpAndSettle();

    expect(typed(tester), 'Sam Smith');
    expect(canContinue(tester), isTrue);
    await expectAccessible(tester);
  });

  testWidgets('a later change to the person keeps what is typed', (tester) async {
    await openAsSam(tester);
    await tester.enterText(field, 'Sammy');

    accounts.person.add(const Person(uid: 'sam', displayName: 'Other'));
    await tester.pumpAndSettle();

    expect(typed(tester), 'Sammy');
  });

  testWidgets('a name saved as the screen closes does not go on', (tester) async {
    await openAsSam(tester);
    await tester.tap(next);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(navigator.pushReplacement(MaterialPageRoute<void>(builder: (_) => const SizedBox())));
    await tester.pump();

    accounts.renamed.complete();
    await tester.pump();
    expect(find.byType(YourNameScreen, skipOffstage: false), findsOneWidget);
    await tester.pumpAndSettle();

    expect(saved, 0);
  });

  testWidgets('002-FR-012: "Continue" saves the name typed, then goes on', (tester) async {
    await openAsSam(tester);
    await tester.enterText(field, 'Sammy');
    await tester.pump();

    await tester.tap(next);
    await tester.pump();
    expect(accounts.renames, ['Sammy']);
    expect(canContinue(tester), isFalse);
    expect(saved, 0);

    accounts.renamed.complete();
    await tester.pumpAndSettle();
    expect(saved, 1);
    expect(canContinue(tester), isTrue);
  });

  testWidgets('002-FR-012: a blank name can\'t be saved', (tester) async {
    await openAsSam(tester);

    await tester.enterText(field, '  ');
    await tester.pump();

    expect(canContinue(tester), isFalse);
  });

  testWidgets('002-FR-012: the field stops at 40 characters and 400 UTF-16 code units', (
    tester,
  ) async {
    await openAsSam(tester);

    await tester.enterText(field, 'a' * 41);
    expect(typed(tester), 'a' * 40);

    // A family emoji is one character and 11 code units: 36 fit in 400.
    const family = '👨‍👩‍👧‍👦';
    await tester.enterText(field, family * 40);
    expect(typed(tester), family * 36);
  });

  testWidgets('a name that fails to save is reported without it, and can be saved again', (
    tester,
  ) async {
    await openAsSam(tester);
    await tester.tap(next);
    accounts.renamed.completeError(Exception('Sam Smith refused'));
    await tester.pumpAndSettle();

    expectReported(tester, 'Saving the name');
    expect(saved, 0);

    await tester.tap(next);
    accounts.renamed.complete();
    await tester.pumpAndSettle();
    expect(saved, 1);
  });

  testWidgets("a name that can't be read is reported, and can be typed", (tester) async {
    await pumpScreen(tester);

    accounts.person.addError(Exception('people/sam refused for Sam Smith'));
    await tester.pumpAndSettle();

    expectReported(tester, 'Reading the name');
    await tester.enterText(field, 'Sam');
    await tester.pump();
    expect(canContinue(tester), isTrue);
  });

  testWidgets('leaving before the name is read or saved does nothing more', (tester) async {
    await pumpScreen(tester);
    await tester.pumpWidget(const SizedBox());
    expect(accounts.person.hasListener, isFalse);

    accounts = _Accounts();
    addTearDown(accounts.close);
    await openAsSam(tester);
    await tester.tap(next);
    await tester.pumpWidget(const SizedBox());
    accounts.renamed.complete();
    await tester.pumpAndSettle();

    expect(saved, 0);
  });
}
