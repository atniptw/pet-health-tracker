import 'package:flutter/material.dart';

import '../../domain/household.dart';
import 'households_screen.dart';

/// The name of the household shown, as an app bar's title. Tapping it opens
/// the person's households (FR-018).
class HouseholdTitle extends StatelessWidget {
  const HouseholdTitle(this.household, {super.key});

  final Household household;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => HouseholdsScreen.open(context),
    style: TextButton.styleFrom(
      foregroundColor: Theme.of(context).colorScheme.onSurface,
      textStyle: Theme.of(context).textTheme.titleLarge,
    ),
    child: Text(household.name, maxLines: 1, overflow: TextOverflow.ellipsis),
  );
}
