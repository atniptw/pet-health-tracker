import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../data/report_failure.dart';
import '../../data/repositories.dart';
import '../../domain/invite.dart';
import '../app_scope.dart';
import '../common/read_failure.dart';
import '../common/try_again_message.dart';

/// Makes an invite to a household and shows its code for the other person to
/// scan, until the invite is used, cancelled or expired (FR-004).
///
/// Making, following or cancelling the invite that fails is reported to the
/// app's error handler. Following that fails keeps the code shown.
class InviteCodeScreen extends StatefulWidget {
  const InviteCodeScreen({super.key, required this.householdId, required this.clock});

  final String householdId;

  /// Tells whether the invite has expired.
  final Clock clock;

  @override
  State<InviteCodeScreen> createState() => _InviteCodeScreenState();
}

class _InviteCodeScreenState extends State<InviteCodeScreen> {
  InviteRepository? _repository;

  /// Null until it is made.
  Invite? _invite;
  StreamSubscription<Invite>? _changes;
  var _failed = false;
  var _cancelling = false;
  var _cancelled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_repository != null) return;
    _repository = AppScope.of(context).invites;
    unawaited(_make());
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    super.dispose();
  }

  Future<void> _make() async {
    try {
      final invite = await _repository!.create(widget.householdId);
      if (!mounted) return;
      _changes = _repository!
          .watch(invite)
          .listen(
            _show,
            onError: (Object _, StackTrace stack) => reportReadFailure('Reading the invite', stack),
          );
      _show(invite);
    } on Object catch (_, stack) {
      reportFailure('Making the invite', stack);
      if (mounted) setState(() => _failed = true);
    }
  }

  void _show(Invite invite) => setState(() => _invite = invite);

  void _tryAgain() {
    setState(() => _failed = false);
    unawaited(_make());
  }

  Future<void> _cancel(Invite invite) async {
    setState(() => _cancelling = true);
    try {
      await _repository!.cancel(invite);
      _cancelled = true;
    } on Object catch (_, stack) {
      reportFailure('Cancelling the invite', stack);
    }
    if (mounted) setState(() => _cancelling = false);
  }

  bool _canBeUsed(Invite invite) =>
      !_cancelled && invite.status == InviteStatus.pending && !invite.isExpired(widget.clock());

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Invite code')),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: switch (_invite) {
            null when _failed => [
              TryAgainMessage('You need to be online to invite someone', onTryAgain: _tryAgain),
            ],
            null => const [],
            final invite when _canBeUsed(invite) => _code(invite),
            _ => const [Text("This code can't be used any more", textAlign: TextAlign.center)],
          },
        ),
      ),
    ),
  );

  List<Widget> _code(Invite invite) => [
    QrImageView(
      data: '${InviteCode(householdId: invite.householdId, token: invite.token)}',
      size: 280,
      // Scanners need the dark squares on a light background, in dark mode
      // too.
      backgroundColor: Colors.white,
      semanticsLabel: 'Invite code',
    ),
    const SizedBox(height: 24),
    const Text('Ask them to scan this with the app', textAlign: TextAlign.center),
    const SizedBox(height: 24),
    OutlinedButton(
      onPressed: _cancelling ? null : () => _cancel(invite),
      child: const Text('Cancel invite'),
    ),
  ];
}
