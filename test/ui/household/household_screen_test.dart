import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/household.dart';
import 'package:pet_health_tracker/domain/invite.dart';
import 'package:pet_health_tracker/ui/app_scope.dart';
import 'package:pet_health_tracker/ui/household/household_screen.dart';
import 'package:pet_health_tracker/ui/invite/invite_code_screen.dart';

import '../../support/screen_checks.dart';
import '../../support/test_app.dart';

/// One household, as the test sends it, on a new stream each time it is
/// followed.
class _Households implements HouseholdRepository {
  final household = StreamController<Household?>();
  final mine = StreamController<Membership?>();
  final members = StreamController<List<Member>>();
  final renames = <({String id, String name, Completer<void> done})>[];

  @override
  Stream<Household?> watch(String householdId) => household.stream.map((sent) => sent);

  @override
  Stream<Membership?> watchMyMembership(String householdId) => mine.stream.map((sent) => sent);

  @override
  Stream<List<Member>> watchMembers(String householdId) => members.stream.map((sent) => sent);

  @override
  Future<void> rename(String householdId, String name) {
    renames.add((id: householdId, name: name, done: Completer()));
    return renames.last.done.future;
  }

  void close() {
    unawaited(household.close());
    unawaited(mine.close());
    unawaited(members.close());
  }

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Invites that are never made, keeping what they were asked for.
class _Invites implements InviteRepository {
  final households = <String>[];

  @override
  Future<Invite> create(String householdId) {
    households.add(householdId);
    return Completer<Invite>().future;
  }

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

const home = Household(id: 'home', name: 'Home', ownerId: 'sam');

void main() {
  late TestApp phone;
  late _Households households;
  late _Invites invites;

  setUp(() async {
    phone = await openTestApp();
    households = _Households();
    addTearDown(households.close);
    invites = _Invites();
  });

  final invite = find.widgetWithText(FilledButton, 'Invite someone');
  final rename = find.widgetWithText(TextButton, 'Rename');
  final save = find.widgetWithText(FilledButton, 'Save');
  final dialog = find.byType(AlertDialog);

  Future<void> pumpScreen(WidgetTester tester, {Household household = home}) => tester.pumpWidget(
    AppScope(
      pets: phone.pets,
      eventTypes: phone.eventTypes,
      events: phone.events,
      households: households,
      invites: invites,
      household: household,
      child: MaterialApp(
        home: HouseholdScreen(householdId: 'home', clock: phone.clock),
      ),
    ),
  );

  Future<void> openAs(WidgetTester tester, Role role) async {
    await pumpScreen(tester);
    households.household.add(home);
    households.mine.add(Membership(uid: 'sam', role: role));
    households.members.add(const [
      Member(uid: 'sam', displayName: 'Sam', role: Role.owner),
      Member(uid: 'alex', displayName: 'Alex', role: Role.admin),
      Member(uid: 'bo', displayName: 'Bo', role: Role.member),
    ]);
    await tester.pumpAndSettle();
  }

  testWidgets('002-US4-S5 002-FR-011: lists the members in order, each with their level', (
    tester,
  ) async {
    await openAs(tester, Role.member);

    final rows = tester.widgetList<ListTile>(find.byType(ListTile));
    expect(
      [for (final row in rows) ((row.title! as Text).data, (row.trailing! as Text).data)],
      [('Sam', 'Owner'), ('Alex', 'Admin'), ('Bo', 'Member')],
    );
    await expectAccessible(tester);
  });

  for (final role in Role.values) {
    testWidgets('002-FR-003: "Rename" is ${role.canRename ? 'offered to' : 'left out for'} '
        'someone who is ${role.name}', (tester) async {
      await openAs(tester, role);

      expect(rename, role == Role.member ? findsNothing : findsOneWidget);
    });
  }

  for (final role in Role.values) {
    testWidgets('002-US2-S1: "Invite someone" is ${role.canInvite ? 'offered to' : 'left out for'} '
        'someone who is ${role.name}', (tester) async {
      await openAs(tester, role);

      expect(invite, role == Role.member ? findsNothing : findsOneWidget);
    });
  }

  testWidgets('002-US2-S1: "Invite someone" opens Invite code for the household', (tester) async {
    await openAs(tester, Role.admin);
    await expectAccessible(tester);

    await tester.tap(invite);
    await tester.pumpAndSettle();

    expect(find.byType(InviteCodeScreen), findsOneWidget);
    expect(invites.households, ['home']);
  });

  testWidgets('a level that changes, or ends, changes what is offered', (tester) async {
    await openAs(tester, Role.member);

    households.mine.add(const Membership(uid: 'sam', role: Role.admin));
    await tester.pumpAndSettle();
    expect(invite, findsOneWidget);
    expect(rename, findsOneWidget);

    households.mine.add(null);
    await tester.pumpAndSettle();
    expect(invite, findsNothing);
    expect(rename, findsNothing);
  });

  testWidgets('a level that can\'t be read is reported and keeps the rest', (tester) async {
    await openAs(tester, Role.owner);

    households.mine.addError(Exception('sam refused'));
    await tester.pumpAndSettle();

    expect(
      tester.takeException(),
      isA<StateError>().having((e) => e.message, 'message', 'Reading your level failed'),
    );
    expect(invite, findsOneWidget);
    expect(find.byType(ListTile), findsNWidgets(3));
  });

  testWidgets('002-FR-003: "Rename" starts from the name and saves the one typed', (tester) async {
    await openAs(tester, Role.owner);
    await tester.tap(rename);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Home'), findsOneWidget);
    await expectAccessible(tester);

    await tester.enterText(find.byType(TextField), 'The Smiths');
    await tester.pump();
    await tester.tap(save);
    await tester.pump();
    expect((households.renames.single.id, households.renames.single.name), ('home', 'The Smiths'));
    expect(tester.widget<FilledButton>(save).onPressed, isNull);

    households.renames.single.done.complete();
    households.household.add(const Household(id: 'home', name: 'The Smiths', ownerId: 'sam'));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(find.text('The Smiths'), findsOneWidget);
  });

  testWidgets('"Cancel" keeps the name', (tester) async {
    await openAs(tester, Role.owner);
    await tester.tap(rename);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(dialog, findsNothing);
    expect(households.renames, isEmpty);
  });

  testWidgets('a rename that fails is reported without the name, and can be saved again', (
    tester,
  ) async {
    await openAs(tester, Role.owner);
    await tester.tap(rename);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pump();

    households.renames.single.done.completeError(Exception('Home refused'));
    await tester.pumpAndSettle();

    expect(
      tester.takeException(),
      isA<StateError>().having((e) => e.message, 'message', 'Renaming the household failed'),
    );
    expect(dialog, findsOneWidget);
    expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
  });

  testWidgets('a rename that ends as or after the dialog closes leaves the screen open', (
    tester,
  ) async {
    await openAs(tester, Role.owner);
    for (final wait in [Duration.zero, const Duration(seconds: 1)]) {
      await tester.tap(rename);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pump();
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(wait);

      households.renames.last.done.complete();
      await tester.pumpAndSettle();

      expect(find.byType(HouseholdScreen), findsOneWidget);
      expect(dialog, findsNothing);
    }
  });

  testWidgets('keeps what it shows when only the current household changes', (tester) async {
    await openAs(tester, Role.owner);

    await pumpScreen(
      tester,
      household: const Household(id: 'home', name: 'The Smiths', ownerId: 'sam'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
    expect(find.byType(ListTile), findsNWidgets(3));
  });

  testWidgets('other repositories → their household and members', (tester) async {
    await openAs(tester, Role.owner);
    final before = households;
    households = _Households();
    addTearDown(households.close);

    await pumpScreen(tester);
    households.household.add(const Household(id: 'home', name: 'Mum', ownerId: 'mum'));
    households.members.add(const [Member(uid: 'mum', displayName: 'Mo', role: Role.owner)]);
    await tester.pumpAndSettle();

    expect(find.text('Mum'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
    expect(find.text('Mo'), findsOneWidget);
    expect(before.mine.hasListener, isFalse);
    expect(rename, findsNothing);
    expect(invite, findsNothing);
  });

  testWidgets('stops following the level once closed', (tester) async {
    await openAs(tester, Role.owner);
    expect(households.mine.hasListener, isTrue);

    await tester.pumpWidget(const SizedBox());

    expect(households.mine.hasListener, isFalse);
  });

  testWidgets('shows no name once the household is gone', (tester) async {
    await openAs(tester, Role.owner);

    households.household.add(null);
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsNothing);
    expect(rename, findsNothing);
  });
}
