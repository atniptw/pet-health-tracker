import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/domain/pet.dart';
import 'package:pet_health_tracker/ui/history/event_tile.dart';

import '../support/household_app.dart';
import '../support/robot.dart';
import '../support/test_app.dart';

void main() {
  testWidgets(
    '002-US1-S1 002-US1-S3 002-SC-004 002-EC-10 001-FR-014 001-SC-004: log signed out, sign '
    'in, start a household, find every pet and event once, rename it, and sign out',
    (tester) async {
      final phone = await openTestApp();
      final app = HouseholdApp(phone);
      final robot = Robot(tester);
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> openFromMenu(String item) async {
        await tap(find.byTooltip('Menu'));
        await tap(find.text(item));
      }

      await tester.pumpWidget(app.whole());
      await tester.pumpAndSettle();
      await robot.addPet('Rex', Species.dog);
      await robot.logEvent('Vomiting');
      await robot.logSomethingElse('Ear shaking');

      await openFromMenu('Share with others');
      await tap(find.text('Continue with Google'));
      await tap(find.text('Start a household'));
      await tap(find.text('Continue'));

      expect(find.widgetWithText(AppBar, "Sam's household"), findsOneWidget);
      await robot.openHistory('Rex');
      expect(find.byType(EventTile), findsNWidgets(2));
      for (final type in ['Vomiting', 'Ear shaking']) {
        expect(
          find.descendant(of: find.byType(EventTile), matching: find.text(type)),
          findsOneWidget,
        );
      }
      await tap(find.byType(BackButton));

      await openFromMenu('Household');
      await tap(find.text('Rename'));
      await tester.enterText(find.byType(TextField), 'The Smiths');
      await tester.pump();
      await tap(find.widgetWithText(FilledButton, 'Save'));
      await tap(find.byType(BackButton));
      expect(find.widgetWithText(AppBar, 'The Smiths'), findsOneWidget);

      await openFromMenu('Account');
      await tap(find.widgetWithText(FilledButton, 'Sign out'));
      expect(find.text('Add your first pet'), findsOneWidget);
      expect(find.text('Rex'), findsNothing);
      expect(find.text('Share with others'), findsOneWidget);
    },
  );
}
