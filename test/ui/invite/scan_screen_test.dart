import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/domain/invite.dart';
import 'package:pet_health_tracker/ui/app_scope.dart';
import 'package:pet_health_tracker/ui/invite/scan_screen.dart';

import '../../support/fake_camera.dart';
import '../../support/screen_checks.dart';
import '../../support/test_app.dart';

void main() {
  const code = InviteCode(
    householdId: '00000000-0000-4000-8000-000000000001',
    token: 'AAAAAAAAAAAAAAAAAAAAAA',
  );
  const other = InviteCode(
    householdId: '00000000-0000-4000-8000-000000000002',
    token: 'AAAAAAAAAAAAAAAAAAAAAA',
  );

  late TestApp phone;
  late FakeCamera camera;
  late List<InviteCode> scanned;

  setUp(() async {
    phone = await openTestApp();
    camera = FakeCamera();
    scanned = [];
  });

  final prompt = find.text("Scan the code on the other person's phone");
  final refused = find.text('Allow the camera in Settings to scan the code');
  final notAnInvite = find.text("That isn't an invite code");

  Future<void> open(WidgetTester tester) => tester.pumpWidget(
    AppScope(
      pets: phone.pets,
      eventTypes: phone.eventTypes,
      events: phone.events,
      camera: camera.call,
      child: MaterialApp(home: ScanScreen(onScanned: scanned.add)),
    ),
  );

  testWidgets('asks to scan the code, and gives the invite scanned', (tester) async {
    await open(tester);
    expect(prompt, findsOneWidget);
    expect(refused, findsNothing);
    expect(notAnInvite, findsNothing);
    await expectAccessible(tester);

    camera.show('$code');
    await tester.pump();

    expect(scanned, [code]);
    expect(notAnInvite, findsNothing);
  });

  testWidgets('gives only the first invite, however often the camera sees one', (tester) async {
    await open(tester);

    camera
      ..show('$code')
      ..show('$code')
      ..show('$other');
    await tester.pump();
    camera.show('https://example.com');
    await tester.pump();

    expect(scanned, [code]);
    expect(notAnInvite, findsNothing);
  });

  testWidgets("says a code isn't an invite, and goes on scanning", (tester) async {
    await open(tester);

    camera.show('https://example.com');
    await tester.pump();
    expect(notAnInvite, findsOneWidget);
    expect(scanned, isEmpty);
    await expectAccessible(tester);

    camera.show('$code');
    await tester.pump();
    expect(scanned, [code]);
    expect(notAnInvite, findsNothing);
  });

  testWidgets('with the camera refused, says to allow it in Settings', (tester) async {
    camera.allowed = false;

    await open(tester);

    expect(refused, findsOneWidget);
    await expectAccessible(tester);
  });
}
