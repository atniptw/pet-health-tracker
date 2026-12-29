import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/invite.dart';
import 'package:pet_health_tracker/ui/app_scope.dart';
import 'package:pet_health_tracker/ui/invite/invite_code_screen.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../support/screen_checks.dart';
import '../../support/test_app.dart';

final now = DateTime.utc(2026, 12, 28, 18);

/// Invites whose making, changes and cancelling the test answers.
class _Invites implements InviteRepository {
  final made = <({String householdId, Completer<Invite> answer})>[];
  final changes = StreamController<Invite>.broadcast();
  final watched = <Invite>[];
  final cancels = <({Invite invite, Completer<void> answer})>[];

  @override
  Future<Invite> create(String householdId) {
    made.add((householdId: householdId, answer: Completer()));
    return made.last.answer.future;
  }

  @override
  Stream<Invite> watch(Invite invite) {
    watched.add(invite);
    return changes.stream;
  }

  @override
  Future<void> cancel(Invite invite) {
    cancels.add((invite: invite, answer: Completer()));
    return cancels.last.answer.future;
  }

  void close() => unawaited(changes.close());

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  const token = 'AAAAAAAAAAAAAAAAAAAAAA';
  const householdId = '00000000-0000-4000-8000-000000000001';

  late TestApp phone;
  late _Invites invites;
  late DateTime clock;

  setUp(() async {
    phone = await openTestApp();
    invites = _Invites();
    addTearDown(invites.close);
    clock = now;
  });

  final qr = find.byType(QrImageView);
  final cancel = find.widgetWithText(OutlinedButton, 'Cancel invite');
  final tryAgain = find.widgetWithText(FilledButton, 'Try again');
  final ended = find.text("This code can't be used any more");
  final offline = find.text('You need to be online to invite someone');

  Invite invite([InviteStatus status = InviteStatus.pending]) => Invite(
    token: token,
    householdId: householdId,
    expiresAt: now.add(const Duration(minutes: 15)),
    status: status,
  );

  Widget screen({_Invites? from, ThemeData? theme}) => AppScope(
    pets: phone.pets,
    eventTypes: phone.eventTypes,
    events: phone.events,
    invites: from ?? invites,
    child: MaterialApp(
      theme: theme,
      home: InviteCodeScreen(householdId: householdId, clock: () => clock),
    ),
  );

  Future<void> open(WidgetTester tester, {ThemeData? theme}) async {
    await tester.pumpWidget(screen(theme: theme));
    invites.made.single.answer.complete(invite());
    await tester.pumpAndSettle();
  }

  Future<void> send(WidgetTester tester, Invite changed) async {
    invites.changes.add(changed);
    await tester.pumpAndSettle();
  }

  void expectReported(WidgetTester tester, String what) => expect(
    tester.takeException(),
    isA<StateError>().having((error) => error.message, 'message', '$what failed'),
  );

  void expectEnded() {
    expect(ended, findsOneWidget);
    expect(qr, findsNothing);
    expect(cancel, findsNothing);
  }

  testWidgets("002-FR-004: shows a new invite's code for the other person to scan", (tester) async {
    await tester.pumpWidget(screen());
    expect(qr, findsNothing);
    expect(offline, findsNothing);
    expect(ended, findsNothing);

    invites.made.single.answer.complete(invite());
    await tester.pumpAndSettle();

    expect(invites.made.single.householdId, householdId);
    expect(invites.watched, [invite()]);
    expect(find.text('Ask them to scan this with the app'), findsOneWidget);
    expect(find.bySemanticsLabel('Invite code'), findsWidgets);
    expect(ended, findsNothing);
    await expectAccessible(tester);
  });

  testWidgets('002-FR-004: the QR code holds the invite code, dark on white in dark mode too', (
    tester,
  ) async {
    Future<Uint8List> drawn() async {
      final paint = find.descendant(of: qr, matching: find.byType(CustomPaint));
      final painter = tester.widget<CustomPaint>(paint).painter! as QrPainter;
      final data = await tester.runAsync(() => painter.toImageData(280));
      return data!.buffer.asUint8List();
    }

    await tester.pumpWidget(
      MaterialApp(home: QrImageView(data: 'pht-join:$householdId:$token', size: 280)),
    );
    final expected = await drawn();

    await open(tester, theme: ThemeData.dark());

    expect(await drawn(), expected);
    expect(tester.widget<QrImageView>(qr).backgroundColor, Colors.white);
  });

  for (final status in [InviteStatus.used, InviteStatus.cancelled]) {
    testWidgets('002-FR-004: an invite ${status.name} while shown takes the code away', (
      tester,
    ) async {
      await open(tester);

      await send(tester, invite(status));

      expectEnded();
    });
  }

  testWidgets('002-FR-004: an invite that expires while shown takes the code away', (tester) async {
    await open(tester);
    clock = now.add(const Duration(minutes: 14, seconds: 59));
    await send(tester, invite());
    expect(qr, findsOneWidget);

    clock = now.add(const Duration(minutes: 15));
    await send(tester, invite());

    expectEnded();
  });

  testWidgets('002-FR-004: "Cancel invite" cancels it, once', (tester) async {
    await open(tester);

    await tester.tap(cancel);
    await tester.pump();

    expect(invites.cancels.single.invite, invite());
    expect(tester.widget<OutlinedButton>(cancel).enabled, isFalse);
    expect(qr, findsOneWidget);

    invites.cancels.single.answer.complete();
    await tester.pumpAndSettle();
    expectEnded();
  });

  testWidgets('a cancel that fails is reported, keeps the code and can be tried again', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(cancel);
    invites.cancels.single.answer.completeError(Exception(token));
    await tester.pumpAndSettle();

    expectReported(tester, 'Cancelling the invite');
    expect(qr, findsOneWidget);
    expect(tester.widget<OutlinedButton>(cancel).enabled, isTrue);
  });

  testWidgets('with no invite made, says to be online, and "Try again" makes one', (tester) async {
    await tester.pumpWidget(screen());
    invites.made.single.answer.completeError(Exception(token));
    await tester.pumpAndSettle();

    expectReported(tester, 'Making the invite');
    expect(offline, findsOneWidget);
    await expectAccessible(tester);

    await tester.tap(tryAgain);
    await tester.pump();
    expect(tryAgain, findsNothing);
    invites.made.last.answer.complete(invite());
    await tester.pumpAndSettle();

    expect(invites.made, hasLength(2));
    expect(qr, findsOneWidget);
    expect(offline, findsNothing);
  });

  testWidgets('a failed read of the invite is reported and keeps the code', (tester) async {
    await open(tester);

    invites.changes.addError(Exception(token));
    await tester.pumpAndSettle();

    expectReported(tester, 'Reading the invite');
    expect(qr, findsOneWidget);
  });

  testWidgets('makes no second invite when the repositories change', (tester) async {
    await open(tester);
    final others = _Invites();

    await tester.pumpWidget(screen(from: others));
    await tester.pumpAndSettle();

    expect(others.made, isEmpty);
    expect(qr, findsOneWidget);
  });

  testWidgets('stops following the invite when closed', (tester) async {
    await open(tester);
    expect(invites.changes.hasListener, isTrue);

    await tester.pumpWidget(const SizedBox());

    expect(invites.changes.hasListener, isFalse);
  });

  for (final fails in [false, true]) {
    testWidgets('closed before the invite is ${fails ? 'refused' : 'made'}, follows nothing', (
      tester,
    ) async {
      await tester.pumpWidget(screen());
      await tester.pumpWidget(const SizedBox());

      final answer = invites.made.single.answer;
      fails ? answer.completeError(Exception(token)) : answer.complete(invite());
      await tester.pumpAndSettle();

      expect(invites.watched, isEmpty);
      if (fails) expectReported(tester, 'Making the invite');
    });
  }

  testWidgets('closed while cancelling, shows nothing more', (tester) async {
    await open(tester);
    await tester.tap(cancel);
    await tester.pumpWidget(const SizedBox());

    invites.cancels.single.answer.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
