import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/ui/household/moving_records.dart';

import '../../support/screen_checks.dart';

void main() {
  /// Each run of the move: what ends it, and what it calls on progress.
  late List<({Completer<void> done, VoidCallback progress})> runs;
  late int moved;

  setUp(() {
    runs = [];
    moved = 0;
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
          onMoved: () => moved++,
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
}
