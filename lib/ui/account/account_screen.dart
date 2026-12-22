import 'package:flutter/material.dart';

import '../../data/report_failure.dart';
import '../app_scope.dart';

/// "Sign out", which first warns how many events haven't been sent yet
/// (EC-11), then goes back to the app's first screen.
///
/// When they can't be counted or signing out fails, that is reported and the
/// screen stays.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  var _signingOut = false;

  Future<void> _signOut() async {
    final accounts = AppScope.of(context).accounts!;
    setState(() => _signingOut = true);
    var signedOut = false;
    try {
      final unsent = await accounts.unsentChanges();
      if (!mounted) return;
      if (unsent == 0 || await _confirms(unsent)) {
        await accounts.signOut();
        signedOut = true;
      }
    } on Object catch (_, stack) {
      reportFailure('Signing out', stack);
    }
    if (!mounted) return;
    setState(() => _signingOut = false);
    if (signedOut) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<bool> _confirms(int unsent) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(
          "$unsent changes haven't been sent yet and will be lost if you sign out now.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sign out anyway'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Account')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FilledButton(onPressed: _signingOut ? null : _signOut, child: const Text('Sign out')),
      ],
    ),
  );
}
