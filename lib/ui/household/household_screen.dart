import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/repositories.dart';
import '../../domain/household.dart';
import '../app_scope.dart';
import '../common/watched_view.dart';
import 'rename_household_dialog.dart';

/// A household's name, "Rename" for those whose level allows it, and its
/// members with their levels (FR-003, FR-011).
///
/// A failed read is reported to the app's error handler and leaves out what
/// it was for until it is read.
class HouseholdScreen extends StatefulWidget {
  const HouseholdScreen({super.key, required this.householdId});

  final String householdId;

  @override
  State<HouseholdScreen> createState() => _HouseholdScreenState();
}

class _HouseholdScreenState extends State<HouseholdScreen> {
  HouseholdRepository? _repository;
  late Stream<Household?> _household;
  late Stream<Membership?> _mine;
  late Stream<List<Member>> _members;

  /// Before the first build, and whenever [AppScope] holds another household
  /// repository than before, follows the household in it.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = AppScope.of(context).households!;
    if (repository == _repository) return;
    _repository = repository;
    _household = repository.watch(widget.householdId);
    _mine = repository.watchMyMembership(widget.householdId);
    _members = repository.watchMembers(widget.householdId);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Household')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        WatchedView(
          stream: _household,
          what: 'Reading the household',
          builder: (context, household) =>
              household == null ? const SizedBox.shrink() : _name(context, household),
        ),
        const SizedBox(height: 16),
        WatchedView(
          stream: _members,
          what: 'Reading the members',
          builder: (context, members) => Column(
            children: [
              for (final member in members)
                ListTile(title: Text(member.displayName), trailing: Text(_label(member.role))),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _name(BuildContext context, Household household) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(household.name, style: Theme.of(context).textTheme.headlineSmall),
        ),
      ),
      WatchedView(
        stream: _mine,
        what: 'Reading your level',
        builder: (context, mine) => mine != null && mine.role.canRename
            ? TextButton(
                onPressed: () => unawaited(RenameHouseholdDialog.show(context, household)),
                child: const Text('Rename'),
              )
            : const SizedBox.shrink(),
      ),
    ],
  );

  static String _label(Role role) => switch (role) {
    Role.owner => 'Owner',
    Role.admin => 'Admin',
    Role.member => 'Member',
  };
}
