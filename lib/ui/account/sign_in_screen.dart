import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/report_failure.dart';
import '../../data/repositories.dart';
import '../app_scope.dart';
import '../household/start_household_screen.dart';
import '../invite/join_screen.dart';

/// Signs in with Google, or with Apple on iOS (FR-001).
///
/// A first sign-in then offers "Start a household" and "Join a household",
/// which ask for the person's name first; a later one closes the screen.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  var _signingIn = false;
  var _offline = false;
  var _firstTime = false;

  Future<void> _signIn(SignInMethod method) async {
    setState(() {
      _signingIn = true;
      _offline = false;
    });
    SignedIn? signedIn;
    var offline = false;
    try {
      signedIn = await AppScope.of(context).accounts!.signIn(method);
    } on NotOnline {
      offline = true;
    } on Object catch (_, stack) {
      reportFailure('Signing in', stack);
    }
    if (!mounted) return;
    if (signedIn?.firstTime == false) {
      // Still mounted while it closes, when popping would close the screen
      // below.
      if (ModalRoute.isCurrentOf(context) ?? false) Navigator.of(context).pop();
      return;
    }
    setState(() {
      _signingIn = false;
      _offline = offline;
      _firstTime = signedIn != null;
    });
  }

  void _open(WidgetBuilder screen) =>
      unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: screen)));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Share with others')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: _firstTime
          ? [
              FilledButton(
                onPressed: () => _open(StartHouseholdScreen.afterName),
                child: const Text('Start a household'),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () => _open(JoinScreen.afterName),
                child: const Text('Join a household'),
              ),
            ]
          : _signInChoices(context),
    ),
  );

  List<Widget> _signInChoices(BuildContext context) => [
    const Text('Sign in so the people you live with can see and log for the same pets.'),
    const SizedBox(height: 24),
    _signInButton('Continue with Google', SignInMethod.google),
    if (Theme.of(context).platform == TargetPlatform.iOS) ...[
      const SizedBox(height: 8),
      _signInButton('Continue with Apple', SignInMethod.apple),
    ],
    if (_offline) ...[const SizedBox(height: 16), const Text('You need to be online to sign in')],
  ];

  Widget _signInButton(String label, SignInMethod method) =>
      FilledButton(onPressed: _signingIn ? null : () => _signIn(method), child: Text(label));
}
