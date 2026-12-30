import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/repositories.dart';
import '../../domain/household.dart';
import '../app_scope.dart';
import '../common/watched_view.dart';
import '../invite/join_screen.dart';
import 'start_household_screen.dart';

/// The person's households, the current one marked. Tapping one makes it the
/// current one and shows its log (FR-018). Offers joining another, and in
/// none, starting one too.
class HouseholdsScreen extends StatefulWidget {
  const HouseholdsScreen({super.key});

  static void open(BuildContext context) => unawaited(
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HouseholdsScreen())),
  );

  @override
  State<HouseholdsScreen> createState() => _HouseholdsScreenState();
}

class _HouseholdsScreenState extends State<HouseholdsScreen> {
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

  void _show(Household household) {
    AppScope.of(context).showHousehold!(household.id);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _start() => unawaited(
    Navigator.of(context).push(MaterialPageRoute<void>(builder: StartHouseholdScreen.afterName)),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Households')),
    body: WatchedView(
      stream: _mine,
      what: 'Reading the households',
      builder: (context, mine) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final household in mine) _household(household),
          if (mine.isEmpty) ...[
            const Text("You're not in a household. Start one or join one."),
            const SizedBox(height: 24),
            FilledButton(onPressed: _start, child: const Text('Start a household')),
          ],
          const SizedBox(height: 8),
          FilledButton(
            onPressed: () => JoinScreen.scan(context),
            child: const Text('Join a household'),
          ),
        ],
      ),
    ),
  );

  Widget _household(Household household) => ListTile(
    title: Text(household.name),
    trailing: household.id == AppScope.of(context).household?.id
        ? const Icon(Icons.check, semanticLabel: 'Current household')
        : null,
    onTap: () => _show(household),
  );
}
