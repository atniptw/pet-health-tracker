import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:pet_health_tracker/ui/invite/device_camera.dart';

/// The phone's side of `mobile_scanner`, whose camera starts unless
/// [failure] is set.
class _Phone extends MobileScannerPlatform {
  final barcodes = StreamController<BarcodeCapture?>.broadcast();
  MobileScannerErrorCode? failure;
  var starts = 0;

  @override
  Stream<BarcodeCapture?> get barcodesStream => barcodes.stream;

  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Widget buildCameraView() => const Text('camera');

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    starts++;
    if (failure case final code?) throw MobileScannerException(errorCode: code);
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: Size(100, 100),
    );
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}

  void close() => unawaited(barcodes.close());
}

void main() {
  late _Phone phone;
  late List<String> texts;

  setUp(() {
    final original = MobileScannerPlatform.instance;
    MobileScannerPlatform.instance = phone = _Phone();
    addTearDown(() => MobileScannerPlatform.instance = original);
    addTearDown(phone.close);
    texts = [];
  });

  final camera = find.text('camera');
  final refused = find.text('refused');
  final failed = find.text("The camera couldn't be started. Close this screen and try again.");

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DeviceCamera(onText: texts.add, refused: const Text('refused')),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Sends the app through [states], as the phone does.
  Future<void> send(WidgetTester tester, List<AppLifecycleState> states) async {
    states.forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pumpAndSettle();
  }

  testWidgets('shows the camera and reports the text of each code it sees', (tester) async {
    await open(tester);
    expect(camera, findsOneWidget);

    phone.barcodes.add(
      const BarcodeCapture(
        barcodes: [
          Barcode(rawValue: 'one'),
          Barcode(),
          Barcode(rawValue: 'two'),
        ],
      ),
    );
    await tester.pump();

    expect(texts, ['one', 'two']);
  });

  testWidgets('refused, starts again when the person comes back from Settings', (tester) async {
    phone.failure = MobileScannerErrorCode.permissionDenied;
    await open(tester);
    expect(refused, findsOneWidget);
    expect(phone.starts, 1);

    await send(tester, [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);
    phone.failure = null;
    await send(tester, [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);

    expect(phone.starts, 2);
    expect(refused, findsNothing);
    expect(camera, findsOneWidget);
  });

  testWidgets('refused, does not ask again when the permission question closes', (tester) async {
    phone.failure = MobileScannerErrorCode.permissionDenied;
    await open(tester);

    await send(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);

    expect(phone.starts, 1);
    expect(refused, findsOneWidget);
  });

  testWidgets('a camera that cannot start says so, and is reported once', (tester) async {
    phone.failure = MobileScannerErrorCode.unsupported;
    await open(tester);

    expect(failed, findsOneWidget);
    expect(refused, findsNothing);
    expect(
      tester.takeException(),
      isA<StateError>().having(
        (error) => error.message,
        'message',
        'Starting the camera (unsupported) failed',
      ),
    );

    await open(tester);
    expect(tester.takeException(), isNull);
  });
}
