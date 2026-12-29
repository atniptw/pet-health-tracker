import 'package:flutter/material.dart';

import '../../domain/invite.dart';
import '../app_scope.dart';
import '../common/centered_message.dart';

/// Shows what the camera sees, reporting the text of each code in it to
/// [onText], as often as it sees the code, or [refused] when the app may not
/// use the camera.
typedef ScanCamera = Widget Function({
  required ValueChanged<String> onText,
  required Widget refused,
});

/// Scans the invite code on the other person's phone (FR-004).
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, required this.onScanned});

  /// Runs once, with the first invite code scanned.
  final ValueChanged<InviteCode> onScanned;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  var _scanned = false;
  var _notAnInvite = false;

  void _read(String text) {
    if (_scanned) return;
    final code = InviteCode.parse(text);
    setState(() {
      _scanned = code != null;
      _notAnInvite = code == null;
    });
    if (code != null) widget.onScanned(code);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Join a household')),
    body: Column(
      children: [
        Expanded(
          child: AppScope.of(context).camera!(
            onText: _read,
            refused: const CenteredMessage('Allow the camera in Settings to scan the code'),
          ),
        ),
        SafeArea(
          minimum: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Text("Scan the code on the other person's phone", textAlign: TextAlign.center),
              if (_notAnInvite)
                const Text("That isn't an invite code", textAlign: TextAlign.center),
            ],
          ),
        ),
      ],
    ),
  );
}
