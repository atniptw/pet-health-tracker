import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/report_failure.dart';
import '../../data/repositories.dart';
import '../../domain/household.dart';
import '../../domain/invite.dart';
import '../account/your_name_screen.dart';
import '../app_scope.dart';
import '../common/centered_message.dart';
import '../common/try_again_message.dart';
import '../household/bring_records_form.dart';
import 'scan_screen.dart';

/// Joins a household with [code] and shows its log, first asking where the
/// pets and events on the phone go, if there are any (FR-002).
///
/// A refused code says why. Joining that fails otherwise is reported to the
/// app's error handler and can be tried again.
class JoinScreen extends StatefulWidget {
  const JoinScreen({super.key, required this.code});

  final InviteCode code;

  /// Opens Scan, then this screen in its place with the code scanned. A code
  /// first seen once Scan is closing is ignored.
  static void scan(BuildContext context) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => ScanScreen(
          onScanned: (code) {
            if (!(ModalRoute.isCurrentOf(context) ?? false)) return;
            unawaited(
              Navigator.of(context)
                  .pushReplacement(MaterialPageRoute<void>(builder: (_) => JoinScreen(code: code))),
            );
          },
        ),
      ),
    ),
  );

  /// Asks for the person's name, then opens Scan as [scan] does.
  static Widget afterName(BuildContext context) => YourNameScreen(onSaved: () => scan(context));

  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  var _started = false;

  /// The household joined, while asking where the phone's records go.
  Household? _joined;
  InviteRefusal? _refusal;
  var _failed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_join());
  }

  Future<void> _join() async {
    final AppScope(:invites, :phoneHasRecords, :showHousehold) = AppScope.of(context);
    try {
      final household = await invites!.join(widget.code);
      final asks = await phoneHasRecords!();
      if (!mounted) return;
      if (asks) {
        setState(() => _joined = household);
      } else {
        showHousehold!(household.id);
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } on InviteRefused catch (refused) {
      if (mounted) setState(() => _refusal = refused.reason);
    } on Object catch (_, stack) {
      reportFailure('Joining the household', stack);
      if (mounted) setState(() => _failed = true);
    }
  }

  void _tryAgain() {
    setState(() => _failed = false);
    unawaited(_join());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Join a household')),
    body: switch ((_joined, _refusal)) {
      (final joined?, _) => BringRecordsForm(
        places: [
          (household: joined, label: 'Bring the pets and events on this phone into ${joined.name}'),
          (household: null, label: 'Keep them in a household of your own'),
        ],
        confirm: 'Continue',
        opens: joined.id,
      ),
      (_, final refusal?) => CenteredMessage(_whyRefused(refusal)),
      _ when _failed => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: TryAgainMessage('You need to be online to join', onTryAgain: _tryAgain),
        ),
      ),
      _ => const SizedBox.shrink(),
    },
  );

  static String _whyRefused(InviteRefusal refusal) => switch (refusal) {
    InviteRefusal.used => 'This invite has already been used',
    InviteRefusal.cancelled => 'This invite was cancelled',
    InviteRefusal.expired => 'This invite has expired. Ask for a new one.',
    InviteRefusal.notAnInvite => "That isn't an invite code",
  };
}
