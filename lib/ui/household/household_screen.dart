import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/repositories.dart';
import '../../domain/household.dart';
import '../app_scope.dart';
import '../common/read_failure.dart';
import '../common/watched_view.dart';
import '../invite/invite_code_screen.dart';
import 'rename_household_dialog.dart';

/// A household's name and its members with their levels, with "Rename" and
/// "Invite someone" for those whose level allows them (FR-003, FR-004,
/// FR-011).
///
/// A failed read is reported to the app's error handler and leaves out what
/// it was for until it is read.
class HouseholdScreen extends StatefulWidget {
  const HouseholdScreen({super.key, required this.householdId, required this.clock});

  final String householdId;

  /// Passed to the invite code screen.
  final Clock clock;

  @override
  State<HouseholdScreen> createState() => _HouseholdScreenState();
}

class _HouseholdScreenState extends State<HouseholdScreen> {
  HouseholdRepository? _repository;
  late Stream<Household?> _household;
  StreamSubscription<Membership?>? _mine;
  late Stream<List<Member>> _members;

  /// The person's level in the household; null until it is read, and once
  /// they aren't in it.
  Role? _role;

  /// Before the first build, and whenever [AppScope] holds another household
  /// repository than before, follows the household in it.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = AppScope.of(context).households!;
    if (repository == _repository) return;
    _repository = repository;
    _household = repository.watch(widget.householdId);
    _members = repository.watchMembers(widget.householdId);
    unawaited(_mine?.cancel());
    _role = null;
    _mine = repository
        .watchMyMembership(widget.householdId)
        .listen(
          (mine) => setState(() => _role = mine?.role),
          onError: (Object _, StackTrace stack) => reportReadFailure('Reading your level', stack),
        );
  }

  @override
  void dispose() {
    unawaited(_mine?.cancel());
    super.dispose();
  }

  void _invite() => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InviteCodeScreen(householdId: widget.householdId, clock: widget.clock),
      ),
    ),
  );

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
        if (_role?.canInvite ?? false) ...[
          const SizedBox(height: 16),
          FilledButton(onPressed: _invite, child: const Text('Invite someone')),
        ],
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
      if (_role?.canRename ?? false)
        TextButton(
          onPressed: () => unawaited(RenameHouseholdDialog.show(context, household)),
          child: const Text('Rename'),
        ),
    ],
  );

  static String _label(Role role) => switch (role) {
    Role.owner => 'Owner',
    Role.admin => 'Admin',
    Role.member => 'Member',
  };
}
