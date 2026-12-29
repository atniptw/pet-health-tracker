import 'package:flutter/widgets.dart';

/// A `ScanCamera` that sees what the test [show]s it.
class FakeCamera {
  /// Whether the app may use it.
  bool allowed = true;

  ValueChanged<String>? _onText;

  Widget call({required ValueChanged<String> onText, required Widget refused}) {
    _onText = onText;
    return allowed ? const SizedBox.expand() : refused;
  }

  void show(String text) => _onText!(text);
}
