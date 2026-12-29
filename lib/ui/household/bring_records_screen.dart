import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/repositories.dart';
import '../../domain/household.dart';
import '../app_scope.dart';
import '../common/watched_view.dart';
import 'bring_records_form.dart';

/// Asks which household the pets and events on the phone go into, and moves
/// them there (EC-06), then shows that household's log.
///
/// Going back leaves them on the phone.
class BringRecordsScreen extends StatefulWidget {
  const BringRecordsScreen({super.key});

  /// Opens the screen in place of every screen above the first.
  static void open(BuildContext context) => unawaited(
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const BringRecordsScreen()),
      (route) => route.isFirst,
    ),
  );

  @override
  State<BringRecordsScreen> createState() => _BringRecordsScreenState();
}

class _BringRecordsScreenState extends State<BringRecordsScreen> {
  HouseholdRepository? _repository;
  late Stream<List<Household>> _mine;

  /// Before the first build, and whenever [AppScope] holds another household
  /// repository than before, follows the person's households in it.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = AppScope.of(context).households!;
    if (repository == _repository) return;
    _repository = repository;
    _mine = repository.watchMine();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Bring records')),
    body: WatchedView(
      stream: _mine,
      what: 'Reading the households',
      builder: (context, mine) => BringRecordsForm(
        heading: 'Bring the pets and events on this phone into',
        places: [
          for (final household in mine) (household: household, label: household.name),
          (household: null, label: 'A new household of my own'),
        ],
        confirm: 'Bring them',
      ),
    ),
  );
}
