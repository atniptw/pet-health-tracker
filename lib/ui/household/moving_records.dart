import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/report_failure.dart';
import '../../data/repositories.dart';
import '../common/try_again_message.dart';

/// How long a move may go without progress before the person is told their
/// records are still on the phone (research §4).
const moveStallLimit = Duration(seconds: 30);

/// Runs [move], saying that the records are moving, then [onMoved].
///
/// When the move fails, or goes [moveStallLimit] without progress, says that
/// the records are still on the phone and offers "Try again", which runs
/// [move] again. A stalled move that finishes by itself still runs
/// [onMoved].
///
/// While [move] is held back by one already running, says which household
/// that one goes to and waits for it in place of [move]. If that one fails,
/// "Try again" runs it again, since some records may have gone with it.
class MovingRecords extends StatefulWidget {
  const MovingRecords({super.key, required this.move, required this.onMoved});

  /// Moves the records, running [onProgress] at each step. Run again while
  /// it is still running, it joins that move.
  final Future<void> Function(VoidCallback onProgress) move;

  /// Runs once, unless the widget is gone by then, with the household the
  /// records went into when it isn't the one [move] was for.
  final void Function(String? elsewhereId) onMoved;

  @override
  State<MovingRecords> createState() => _MovingRecordsState();
}

class _MovingRecordsState extends State<MovingRecords> {
  Timer? _stall;
  var _stopped = false;
  var _moved = false;

  /// The move that held back [MovingRecords.move] and takes its place.
  AlreadyMoving? _held;

  /// Counts the runs of the move, so that only the latest one's failure
  /// counts.
  var _run = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_move());
  }

  @override
  void dispose() {
    _stall?.cancel();
    super.dispose();
  }

  Future<void> _move() async {
    final run = ++_run;
    _progress();
    try {
      await _moveOrWait();
    } on Object catch (_, stack) {
      if (run != _run) return;
      reportFailure('Moving the records', stack);
      _stop();
      return;
    }
    if (!mounted || _moved) return;
    _moved = true;
    _stall?.cancel();
    widget.onMoved(_held?.householdId);
  }

  /// Runs the move, or waits for the one already running.
  Future<void> _moveOrWait() async {
    try {
      await (_held?.tryAgain ?? widget.move)(_progress);
    } on AlreadyMoving catch (held) {
      if (!mounted) return;
      _stall?.cancel();
      setState(() {
        _stopped = false;
        _held = held;
      });
      await held.done;
    }
  }

  void _progress() {
    if (!mounted) return;
    _stall?.cancel();
    _stall = Timer(moveStallLimit, _stop);
    setState(() => _stopped = false);
  }

  void _stop() {
    _stall?.cancel();
    if (mounted) setState(() => _stopped = true);
  }

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: _stopped
          ? StillOnThisPhone(onTryAgain: _move)
          : Text(switch (_held?.householdName) {
              null => 'Moving your pets and events…',
              final name => 'Your pets and events are already moving into $name.',
            }, textAlign: TextAlign.center),
    ),
  );
}

/// Says that the records are still on the phone, with "Try again".
class StillOnThisPhone extends StatelessWidget {
  const StillOnThisPhone({super.key, required this.onTryAgain});

  final VoidCallback onTryAgain;

  @override
  Widget build(BuildContext context) => TryAgainMessage(
    "Your pets and events are still on this phone. Try again when you're online.",
    onTryAgain: onTryAgain,
  );
}
