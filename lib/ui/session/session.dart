import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/local/local_settings.dart';
import '../../data/repositories.dart';
import '../../domain/household.dart';
import '../../domain/person.dart';
import '../app_scope.dart';
import '../common/centered_message.dart';
import '../common/read_failure.dart';
import '../household/moving_records.dart';
import '../invite/scan_screen.dart';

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
///
/// Before the person's first log is shown, and whenever none is, an
/// unfinished move of the phone's records is finished first, or dropped if
/// the person isn't in the household it goes to (research §4).
///
/// When a household opens as the person's first log after signing in or
/// starting the app, and [phoneHasRecords], [AppScope.asksToBring] is set. A
/// household that opens after that doesn't set it.
class Session extends StatefulWidget {
  const Session({
    super.key,
    required this.phone,
    required this.accounts,
    required this.households,
    required this.invites,
    required this.camera,
    required this.settings,
    required this.openHousehold,
    required this.phoneHasRecords,
    required this.loadFailed,
    required this.child,
  });

  final LogRepositories phone;
  final AccountRepository accounts;
  final HouseholdRepository households;
  final InviteRepository invites;
  final ScanCamera camera;
  final LocalSettings settings;
  final OpenHousehold openHousehold;

  /// Whether there are pets or events on the phone.
  final Future<bool> Function() phoneHasRecords;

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

  /// The household whose log is shown, as last read.
  Household? _household;

  /// The person's households as last read.
  List<Household>? _latest;

  /// The household an unfinished move goes to, while it is being finished.
  String? _finishing;

  /// The household asked for with [AppScope.showHousehold], until a log is
  /// next shown or opening one fails.
  String? _next;

  /// Whether a log has shown since the person signed in.
  bool _hasShown = false;

  bool _asksToBring = false;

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
    _latest = null;
    if (person == null) {
      _uid = null;
      _showPhone();
      return;
    }
    if (_uid != null) _show(null, null);
    setState(() => _uid = person.uid);
    _hasShown = false;
    _mine = widget.households.watchMine().listen(
      _choose,
      onError: (Object _, StackTrace stack) => _fail('Reading the households', stack),
    );
  }

  /// Opens the household asked for if it is among [mine]. Otherwise keeps
  /// showing the one shown if it is there, and opens the current one if not;
  /// shows the phone's log when [mine] is empty. A household is saved as the
  /// current one once it is shown.
  Future<void> _choose(List<Household> mine) async {
    final request = ++_request;
    _latest = mine;
    final shown = _byId(mine, _household?.id);
    final next = _byId(mine, _next);
    if (shown != null) setState(() => _household = shown);
    if (shown != null && (next == null || next.id == shown.id)) return;
    final uid = _uid!;
    final Household household;
    final LogRepositories log;
    final bool asksToBring;
    try {
      if ((_log == null || !_hasShown) && await _finishesMove(mine, request)) return;
      if (request != _request) return;
      if (mine.isEmpty) return _showPhone();
      household = next ?? await _currentAmong(mine);
      log = await widget.openHousehold(household.id, uid);
      asksToBring = !_hasShown && await _phoneHasRecords();
    } on Object catch (_, stack) {
      if (request == _request) _failToOpen(stack, keep: shown != null);
      return;
    }
    if (request != _request) return;
    _show(household, log, asksToBring: asksToBring);
    await widget.settings.setCurrentHouseholdId(household.id);
  }

  /// Whether an unfinished move into one of [mine] has to finish before
  /// their log is shown, hiding the phone's. Drops a move into any other household.
  Future<bool> _finishesMove(List<Household> mine, int request) async {
    final householdId = await widget.settings.movingToHousehold();
    if (request != _request || !mounted) return false;
    if (householdId != null && mine.any((household) => household.id == householdId)) {
      setState(() {
        _finishing = householdId;
        _log = null;
      });
      return true;
    }
    setState(() => _finishing = null);
    if (householdId != null) await widget.settings.clearMovingToHousehold();
    return false;
  }

  /// A failed read is reported, and leaves the records for the next start.
  Future<bool> _phoneHasRecords() async {
    try {
      return await widget.phoneHasRecords();
    } on Object catch (_, stack) {
      reportReadFailure('Reading the records on the phone', stack);
      return false;
    }
  }

  void _showHousehold(String householdId) {
    _next = householdId;
    if (_latest case final mine?) unawaited(_choose(mine));
  }

  static Household? _byId(List<Household> mine, String? id) =>
      mine.where((household) => household.id == id).firstOrNull;

  Future<Household> _currentAmong(List<Household> mine) async {
    final saved = await widget.settings.currentHouseholdId();
    return _byId(mine, saved) ?? mine.first;
  }

  /// Hides a household still shown, unless told to [keep] it because the
  /// person is still in it.
  void _failToOpen(StackTrace stack, {required bool keep}) {
    _next = null;
    if (_household != null && !keep) _show(null, null);
    _fail('Opening the household', stack);
  }

  void _showPhone() => _show(null, widget.phone);

  void _show(Household? household, LogRepositories? log, {bool asksToBring = false}) {
    _request++;
    _hasShown = true;
    _next = null;
    if (!mounted) return;
    setState(() {
      _household = household;
      _log = log;
      _asksToBring = asksToBring;
      _finishing = null;
      _failed = false;
    });
  }

  void _fail(String what, StackTrace stack) {
    reportReadFailure(what, stack);
    if (mounted) setState(() => _failed = true);
  }

  @override
  Widget build(BuildContext context) => switch (_log) {
    null when _finishing != null => _finishMove(_finishing!),
    null when _failed => MaterialApp(home: Material(child: CenteredMessage(widget.loadFailed))),
    null => const SizedBox.shrink(),
    final log => AppScope(
      pets: log.pets,
      eventTypes: log.eventTypes,
      events: log.events,
      accounts: widget.accounts,
      households: widget.households,
      invites: widget.invites,
      camera: widget.camera,
      signedIn: _uid != null,
      household: _household,
      showHousehold: _showHousehold,
      phoneHasRecords: _phoneHasRecords,
      asksToBring: _asksToBring,
      child: widget.child,
    ),
  };

  Widget _finishMove(String householdId) => MaterialApp(
    home: Scaffold(
      body: MovingRecords(
        key: ValueKey(householdId),
        move: (onProgress) =>
            widget.households.bringPhoneRecords(householdId, onProgress: onProgress),
        onMoved: (_) {
          if (_latest case final mine?) unawaited(_choose(mine));
        },
      ),
    ),
  );
}
