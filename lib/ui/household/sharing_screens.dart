import 'dart:async';

import 'package:flutter/material.dart';

import '../account/account_screen.dart';
import '../account/sign_in_screen.dart';
import '../app_scope.dart';
import 'household_screen.dart';
import 'start_household_screen.dart';

/// A screen about sharing, offered on the app's first screens as [label].
class SharingScreen {
  const SharingScreen(this.label, this._builder);

  final String label;
  final WidgetBuilder _builder;

  void open(BuildContext context) =>
      unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: _builder)));

  /// The ones for whoever is using the phone, by whether they are signed in
  /// and have a household; none where signing in isn't offered.
  static List<SharingScreen> offered(AppScope scope) {
    if (scope.accounts == null) return const [];
    if (!scope.signedIn) return [SharingScreen('Share with others', (_) => const SignInScreen())];
    return [
      switch (scope.household) {
        null => const SharingScreen('Start a household', StartHouseholdScreen.afterName),
        final household => SharingScreen(
          'Household',
          (_) => HouseholdScreen(householdId: household.id),
        ),
      },
      SharingScreen('Account', (_) => const AccountScreen()),
    ];
  }
}
