import 'package:flutter/material.dart';

import '../../data/repositories.dart';
import '../../domain/household.dart';
import '../account/your_name_screen.dart';
import '../app_scope.dart';
import 'moving_records.dart';

/// Creates a household for the signed-in person and moves the phone's
/// records into it, then goes back to the app's first screen, Log.
class StartHouseholdScreen extends StatefulWidget {
  const StartHouseholdScreen({super.key});

  /// Opens the screen in place of every screen above the first, so that
  /// going back from it can't lead to starting a second household.
  static void open(BuildContext context) => Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute<void>(builder: (_) => const StartHouseholdScreen()),
    (route) => route.isFirst,
  );

  /// Asks for the person's name, then opens the screen. If a household
  /// started earlier has opened meanwhile, goes back to the app's first
  /// screen instead.
  static Widget afterName(BuildContext context) => YourNameScreen(
    onSaved: () => AppScope.of(context).household == null
        ? open(context)
        : Navigator.of(context).popUntil((route) => route.isFirst),
  );

  @override
  State<StartHouseholdScreen> createState() => _StartHouseholdScreenState();
}

class _StartHouseholdScreenState extends State<StartHouseholdScreen> {
  /// The household created or being created; null once creating it failed.
  Future<Household>? _household;

  /// Moves the records into the household already created, if there is one.
  Future<void> _start(HouseholdRepository households, VoidCallback onProgress) async {
    final Household household;
    try {
      household = await (_household ??= households.create());
    } on Object {
      _household = null;
      rethrow;
    }
    onProgress();
    await households.bringPhoneRecords(household.id, onProgress: onProgress);
  }

  void _showLog(String? elsewhereId) {
    if (elsewhereId != null) AppScope.of(context).showHousehold!(elsewhereId);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final households = AppScope.of(context).households!;
    return Scaffold(
      appBar: AppBar(title: const Text('Start a household')),
      body: MovingRecords(move: (onProgress) => _start(households, onProgress), onMoved: _showLog),
    );
  }
}
