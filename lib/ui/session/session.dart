import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/local/local_settings.dart';
import '../../data/repositories.dart';
import '../../domain/household.dart';
import '../../domain/person.dart';
import '../app_scope.dart';
import '../common/centered_message.dart';
import '../common/read_failure.dart';

/// Opens the event log of a household for its member with the given uid.
typedef OpenHousehold = Future<LogRepositories> Function(String householdId, String uid);

/// Gives [child] an [AppScope] with the event log of whoever is using the
/// phone: signed in, their current household's; signed out or in no
/// household, the phone's own (002 FR-018).
///
/// The current household is the one in [settings], or else the person's
/// first by name, which is then saved there. Shows nothing until it knows
/// which log to show. A failed read is reported to the app's error handler
/// and keeps the log shown, unless it is of a household the person is no
/// longer in; while none is shown, it shows [loadFailed].
class Session extends StatefulWidget {
  const Session({
    super.key,
    required this.phone,
    required this.accounts,
    required this.households,
    required this.settings,
    required this.openHousehold,
    required this.loadFailed,
    required this.child,
  });

  final LogRepositories phone;
  final AccountRepository accounts;
  final HouseholdRepository households;
  final LocalSettings settings;
  final OpenHousehold openHousehold;

  /// Shown when a read fails while no log is shown.
  final String loadFailed;

  final Widget child;

  @override
  State<Session> createState() => _SessionState();
}

class _SessionState extends State<Session> {
  late final StreamSubscription<Person?> _person;
  StreamSubscription<List<Household>>? _mine;

  /// The signed-in person whose households are followed.
  String? _uid;

  /// The household whose log is shown.
  String? _householdId;

  LogRepositories? _log;
  bool _failed = false;

  /// Counts what was asked for, so that a household that finishes opening
  /// after something else was asked for isn't shown.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _person = widget.accounts.watchPerson().listen(
      _follow,
      onError: (Object _, StackTrace stack) => _fail('Reading who is signed in', stack),
    );
  }

  @override
  void dispose() {
    unawaited(_person.cancel());
    unawaited(_mine?.cancel());
    super.dispose();
  }

  /// Follows [person]'s households, hiding the ones of whoever was signed in
  /// before; shows the phone's log while nobody is signed in.
  void _follow(Person? person) {
    if (person != null && person.uid == _uid) return;
    unawaited(_mine?.cancel());
    _mine = null;
    if (person == null) {
      _uid = null;
      _showPhone();
      return;
    }
    if (_uid != null) _show(null, null);
    _uid = person.uid;
    _mine = widget.households.watchMine().listen(
      _choose,
      onError: (Object _, StackTrace stack) => _fail('Reading the households', stack),
    );
  }

  /// Keeps showing the household shown if it is among [mine], and opens the
  /// current one otherwise; shows the phone's log when [mine] is empty. A
  /// household is saved as the current one once it is shown.
  Future<void> _choose(List<Household> mine) async {
    if (mine.isEmpty) return _showPhone();
    final request = ++_request;
    if (mine.any((household) => household.id == _householdId)) return;
    final uid = _uid!;
    final String id;
    final LogRepositories log;
    try {
      id = await _currentAmong(mine);
      log = await widget.openHousehold(id, uid);
    } on Object catch (_, stack) {
      if (request == _request) _failToOpen(stack);
      return;
    }
    if (request != _request) return;
    _show(id, log);
    await widget.settings.setCurrentHouseholdId(id);
  }

  Future<String> _currentAmong(List<Household> mine) async {
    final saved = await widget.settings.currentHouseholdId();
    return mine.any((household) => household.id == saved) ? saved! : mine.first.id;
  }

  /// Hides a household still shown, since the person is no longer in it.
  void _failToOpen(StackTrace stack) {
    if (_householdId != null) _show(null, null);
    _fail('Opening the household', stack);
  }

  void _showPhone() => _show(null, widget.phone);

  void _show(String? householdId, LogRepositories? log) {
    _request++;
    if (!mounted) return;
    setState(() {
      _householdId = householdId;
      _log = log;
      _failed = false;
    });
  }

  void _fail(String what, StackTrace stack) {
    reportReadFailure(what, stack);
    if (mounted) setState(() => _failed = true);
  }

  @override
  Widget build(BuildContext context) => switch (_log) {
    null when _failed => MaterialApp(home: Material(child: CenteredMessage(widget.loadFailed))),
    null => const SizedBox.shrink(),
    final log => AppScope(
      pets: log.pets,
      eventTypes: log.eventTypes,
      events: log.events,
      accounts: widget.accounts,
      households: widget.households,
      child: widget.child,
    ),
  };
}
