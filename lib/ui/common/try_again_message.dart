import 'package:flutter/material.dart';

/// [text], centered, above a "Try again" button.
class TryAgainMessage extends StatelessWidget {
  const TryAgainMessage(this.text, {super.key, required this.onTryAgain});

  final String text;
  final VoidCallback onTryAgain;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(text, textAlign: TextAlign.center),
      const SizedBox(height: 24),
      FilledButton(onPressed: onTryAgain, child: const Text('Try again')),
    ],
  );
}
