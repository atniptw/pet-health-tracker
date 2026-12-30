import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/domain/invite.dart';
import 'package:pet_health_tracker/domain/pet.dart';
import 'package:pet_health_tracker/ui/history/event_tile.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:uuid/uuid.dart';

import '../support/household_app.dart';
import '../support/robot.dart';
import '../support/test_app.dart';

void main() {
  testWidgets(
    '002-US2-S1 002-US2-S2 002-US2-S3 002-FR-005 002-EC-09: the owner invites, the second person '
    'joins and sees everything logged before, the code refuses a third person, and they join with '
    'another and keep the household they had',
    (tester) async {
      final firestore = FakeFirebaseFirestore();
      Future<HouseholdApp> phoneOf(String name) async => HouseholdApp(
        await openTestApp(ids: const Uuid().v4),
        name: name,
        shared: firestore,
      );
      final sam = await phoneOf('Sam');
      final alex = await phoneOf('Alex');
      final bo = await phoneOf('Bo');
      final robot = Robot(tester);

      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      /// Opens the app on the phone of [person].
      Future<void> pickUp(HouseholdApp person) async {
        await tester.pumpWidget(KeyedSubtree(key: ObjectKey(person), child: person.whole()));
        await tester.pumpAndSettle();
      }

      Future<void> signIn() async {
        await tap(find.text('Share with others'));
        await tap(find.text('Continue with Google'));
      }

      Future<void> startHousehold() async {
        await tap(find.text('Start a household'));
        await tap(find.text('Continue'));
      }

      /// On Sam's phone: shows a new invite code, and gives what it holds.
      Future<String> invite() async {
        await pickUp(sam);
        await tap(find.byTooltip('Menu'));
        await tap(find.text('Household'));
        await tap(find.text('Invite someone'));
        expect(find.byType(QrImageView), findsOneWidget);
        final home = (await firestore.collection('households').get()).docs.singleWhere(
          (household) => household['ownerId'] == 'sam',
        );
        final invites = await home.reference.collection('invites').get();
        final pending = invites.docs.singleWhere((invite) => invite['status'] == 'pending');
        return '${InviteCode(householdId: home.id, token: pending.id)}';
      }

      Future<void> scan(HouseholdApp person, String code) async {
        person.camera.show(code);
        await tester.pumpAndSettle();
      }

      void expectLogOf(String household, {required String pet}) {
        expect(find.widgetWithText(AppBar, household), findsOneWidget);
        expect(find.widgetWithText(ListView, pet), findsOneWidget);
      }

      await pickUp(sam);
      await robot.addPet('Rex', Species.dog);
      await robot.logEvent('Vomiting');
      await robot.logSomethingElse('Ear shaking');
      await tap(find.byTooltip('Menu'));
      await signIn();
      await startHousehold();
      final first = await invite();

      await pickUp(alex);
      await signIn();
      await tap(find.text('Join a household'));
      await tap(find.text('Continue'));
      await scan(alex, first);

      expectLogOf("Sam's household", pet: 'Rex');
      await robot.openHistory('Rex');
      expect(find.byType(EventTile), findsNWidgets(2));
      for (final type in ['Vomiting', 'Ear shaking']) {
        expect(
          find.descendant(of: find.byType(EventTile), matching: find.text(type)),
          findsOneWidget,
        );
      }

      await pickUp(bo);
      await robot.addPet('Mia', Species.cat);
      await tap(find.byTooltip('Menu'));
      await signIn();
      await startHousehold();
      await tap(find.text("Bo's household"));
      await tap(find.text('Join a household'));
      await scan(bo, first);
      expect(find.text('This invite has already been used'), findsOneWidget);

      final second = await invite();
      await pickUp(bo);
      expectLogOf("Bo's household", pet: 'Mia');
      await tap(find.text("Bo's household"));
      await tap(find.text('Join a household'));
      await scan(bo, second);

      expectLogOf("Sam's household", pet: 'Rex');
      await tap(find.text("Sam's household"));
      await tap(find.text("Bo's household"));
      expectLogOf("Bo's household", pet: 'Mia');
    },
  );
}
