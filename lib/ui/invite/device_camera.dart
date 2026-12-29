import 'package:flutter/widgets.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../data/report_failure.dart';
import '../common/centered_message.dart';

/// The phone's own camera, as a `ScanCamera`. Asks for permission to use it
/// the first time.
///
/// Refused, it starts again when the person comes back to the app, since they
/// may have allowed it in Settings. A camera that can't start for another
/// reason is reported to the app's error handler.
class DeviceCamera extends StatefulWidget {
  const DeviceCamera({super.key, required this.onText, required this.refused});

  final ValueChanged<String> onText;
  final Widget refused;

  @override
  State<DeviceCamera> createState() => _DeviceCameraState();
}

class _DeviceCameraState extends State<DeviceCamera> {
  /// Counts the scanners started: a refused one never starts again itself.
  var _starts = 0;

  @override
  Widget build(BuildContext context) => MobileScanner(
    key: ValueKey(_starts),
    onDetect: (capture) =>
        capture.barcodes.map((code) => code.rawValue).nonNulls.forEach(widget.onText),
    errorBuilder: (_, error) => switch (error.errorCode) {
      MobileScannerErrorCode.permissionDenied => _Refused(
        onReturn: () => setState(() => _starts++),
        child: widget.refused,
      ),
      final code => _Failed(code),
    },
  );
}

/// [child], running [onReturn] when the person comes back to the app.
class _Refused extends StatefulWidget {
  const _Refused({required this.onReturn, required this.child});

  final VoidCallback onReturn;
  final Widget child;

  @override
  State<_Refused> createState() => _RefusedState();
}

class _RefusedState extends State<_Refused> {
  /// Listens for the app being shown, not resumed: closing the system's
  /// permission question resumes the app too, and would ask it again.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onShow: () => widget.onReturn());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Says that the camera couldn't be started, and reports [code] once.
class _Failed extends StatefulWidget {
  const _Failed(this.code);

  final MobileScannerErrorCode code;

  @override
  State<_Failed> createState() => _FailedState();
}

class _FailedState extends State<_Failed> {
  @override
  void initState() {
    super.initState();
    reportFailure('Starting the camera (${widget.code.name})', StackTrace.current);
  }

  @override
  Widget build(BuildContext context) =>
      const CenteredMessage("The camera couldn't be started. Close this screen and try again.");
}
