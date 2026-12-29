import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/ui/household/moving_records.dart';

import '../../support/screen_checks.dart';

void main() {
  /// Each run of the move: what ends it, and what it calls on progress.
  late List<({Completer<void> done, VoidCallback progress})> runs;
  late int moved;

  /// Where the records went, when it isn't where the move was for.
  String? movedElsewhere;

  setUp(() {
    runs = [];
    moved = 0;
    movedElsewhere = null;
  });

  const moving = 'Moving your pets and events…';
  const stillHere = "Your pets and events are still on this phone. Try again when you're online.";
  final again = find.widgetWithText(FilledButton, 'Try again');

  Future<void> pumpMove(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MovingRecords(
          move: (onProgress) {
            final done = Completer<void>();
            runs.add((done: done, progress: onProgress));
            return done.future;
          },
          onMoved: (elsewhere) {
            moved++;
            movedElsewhere = elsewhere;
          },
        ),
      ),
    ),
  );

  void expectMoving() {
    expect(find.text(moving), findsOneWidget);
    expect(again, findsNothing);
  }

  void expectStopped() {
    expect(find.text(stillHere), findsOneWidget);
    expect(find.text(moving), findsNothing);
    expect(again, findsOneWidget);
  }

  testWidgets('says the records are moving until they have', (tester) async {
    await pumpMove(tester);
    expectMoving();
    await expectAccessible(tester);
    expect(moved, 0);

    runs.single.done.complete();
    await tester.pump();
    expect(moved, 1);

    await tester.pump(moveStallLimit);
    expectMoving();
  });

  testWidgets('002-SC-004: a failure says the records are still here, and "Try again" runs the '
      'move again', (tester) async {
    await pumpMove(tester);

    runs.single.done.completeError(Exception('Max refused'));
    await tester.pump();

    expect(
      tester.takeException(),
      isA<StateError>().having((e) => e.message, 'message', 'Moving the records failed'),
    );
    expectStopped();
    await expectAccessible(tester);

    await tester.tap(again);
    await tester.pump();
    expect(runs, hasLength(2));
    expectMoving();

    runs.last.done.complete();
    await tester.pump();
    expect(moved, 1);
  });

  testWidgets('30 seconds without progress offers "Try again"', (tester) async {
    await pumpMove(tester);
    await tester.pump(const Duration(seconds: 29));
    expectMoving();

    runs.single.progress();
    await tester.pump(const Duration(seconds: 29));
    expectMoving();

    await tester.pump(const Duration(seconds: 1));
    expectStopped();

    runs.single.progress();
    await tester.pump();
    expectMoving();
  });

  testWidgets('002-SC-004: a stalled move that finishes by itself goes on', (tester) async {
    await pumpMove(tester);
    await tester.pump(moveStallLimit);
    expectStopped();

    runs.single.done.complete();
    await tester.pump();

    expect(moved, 1);
  });

  testWidgets('goes on once when both the stalled run and "Try again" finish', (tester) async {
    await pumpMove(tester);
    await tester.pump(moveStallLimit);
    await tester.tap(again);
    await tester.pump();

    for (final run in runs) {
      run.done.complete();
    }
    await tester.pump();

    expect(runs, hasLength(2));
    expect(moved, 1);
  });

  testWidgets('a failure that both runs share is reported once', (tester) async {
    await pumpMove(tester);
    await tester.pump(moveStallLimit);
    await tester.tap(again);
    await tester.pump();

    runs.first.done.completeError(Exception('refused'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expectMoving();

    runs.last.done.completeError(Exception('refused'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isA<StateError>());
    expectStopped();
  });

  testWidgets('a move that goes on once the screen is gone does nothing there', (tester) async {
    await pumpMove(tester);
    await tester.pumpWidget(const SizedBox());

    runs.single.progress();
    runs.single.done.complete();
    await tester.pump(moveStallLimit);

    expect(moved, 0);
  });

  testWidgets('a move that fails once the screen is gone is only reported', (tester) async {
    await pumpMove(tester);
    await tester.pumpWidget(const SizedBox());

    runs.single.done.completeError(Exception('refused'));
    await tester.pump();

    expect(tester.takeException(), isA<StateError>());
  });

  group('held back by a move that is already running', () {
    late Completer<void> other;
    late List<({Completer<void> done, VoidCallback progress})> otherRuns;
    const movingHome = 'Your pets and events are already moving into Home.';

    setUp(() => otherRuns = []);

    AlreadyMoving alreadyMoving({String? name = 'Home'}) {
      other = Completer();
      return AlreadyMoving(
        'home',
        householdName: name,
        done: other.future,
        tryAgain: (onProgress) {
          otherRuns.add((done: Completer(), progress: onProgress));
          return otherRuns.last.done.future;
        },
      );
    }

    Future<void> pumpHeldBack(WidgetTester tester, {String? name = 'Home'}) async {
      await pumpMove(tester);
      runs.single.done.completeError(alreadyMoving(name: name));
      await tester.pumpAndSettle();
    }

    testWidgets('002-SC-004: says where the records are going, then goes on there', (tester) async {
      await pumpHeldBack(tester);
      expect(find.text(movingHome), findsOneWidget);
      expect(find.text(moving), findsNothing);
      await expectAccessible(tester);

      await tester.pump(moveStallLimit);
      expect(find.text(movingHome), findsOneWidget);
      expect(again, findsNothing);
      expect(moved, 0);

      other.complete();
      await tester.pumpAndSettle();
      expect(moved, 1);
      expect(movedElsewhere, 'home');
      expect(runs, hasLength(1));
    });

    testWidgets('002-SC-004: when that move fails, "Try again" runs that one again', (
      tester,
    ) async {
      await pumpHeldBack(tester);
      other.completeError(Exception('refused'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isA<StateError>());
      expectStopped();

      await tester.tap(again);
      await tester.pumpAndSettle();
      expect(runs, hasLength(1));
      expect(otherRuns, hasLength(1));
      expect(find.text(movingHome), findsOneWidget);

      await tester.pump(const Duration(seconds: 29));
      otherRuns.single.progress();
      await tester.pump(const Duration(seconds: 29));
      expect(find.text(movingHome), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expectStopped();

      otherRuns.single.done.complete();
      await tester.pumpAndSettle();
      expect(moved, 1);
      expect(movedElsewhere, 'home');
    });

    testWidgets('learning it after stalling replaces "Try again"', (tester) async {
      await pumpMove(tester);
      await tester.pump(moveStallLimit);
      expectStopped();

      runs.single.done.completeError(alreadyMoving());
      await tester.pumpAndSettle();

      expect(find.text(movingHome), findsOneWidget);
      expect(again, findsNothing);
    });

    testWidgets('into a household they cannot read, only says they are moving', (tester) async {
      await pumpHeldBack(tester, name: null);

      expectMoving();
    });

    testWidgets('learning it once the screen is gone does nothing', (tester) async {
      await pumpMove(tester);
      await tester.pumpWidget(const SizedBox());

      runs.single.done.completeError(alreadyMoving());
      other.complete();
      await tester.pumpAndSettle();

      expect(moved, 0);
    });
  });
}
