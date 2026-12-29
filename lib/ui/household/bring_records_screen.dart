import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/report_failure.dart';
import '../../data/repositories.dart';
import '../../domain/household.dart';
import '../app_scope.dart';
import '../common/watched_view.dart';
import 'moving_records.dart';
import 'same_pet_questions.dart';

/// Where the records can go: one of the person's households, or a new one
/// when [householdId] is null.
typedef _Place = ({String? householdId});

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
  _Place? _place;

  /// The questions about [_place]'s pets; null until they are read.
  List<SamePetQuestion>? _questions;
  Map<SamePetQuestion, bool> _answers = const {};
  var _failed = false;
  var _moving = false;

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

  /// Reads the questions about [place]'s pets, unless another place is picked
  /// meanwhile. A failed read is reported and can be tried again.
  Future<void> _pick(_Place place) async {
    setState(() {
      _place = place;
      _questions = place.householdId == null ? const [] : null;
      _answers = const {};
      _failed = false;
    });
    if (place.householdId case final householdId?) {
      List<SamePetQuestion>? questions;
      try {
        questions = await _repository!.samePets(householdId);
      } on Object catch (_, stack) {
        reportFailure('Reading the same-named pets', stack);
      }
      if (!mounted || _place != place) return;
      setState(() {
        _questions = questions;
        _failed = questions == null;
      });
    }
  }

  /// Run again, carries on with the same household: [_place] holds it once it
  /// is made, and [HouseholdRepository.create] returns one still being made.
  Future<void> _move(VoidCallback onProgress) async {
    final householdId = _place!.householdId ?? (await _repository!.create()).id;
    _place = (householdId: householdId);
    onProgress();
    await _repository!.bringPhoneRecords(
      householdId,
      samePets: SamePetQuestions.samePets(_answers),
      onProgress: onProgress,
    );
  }

  void _showHousehold(String? elsewhereId) {
    AppScope.of(context).showHousehold!(elsewhereId ?? _place!.householdId!);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Bring records')),
    body: _moving
        ? MovingRecords(move: _move, onMoved: _showHousehold)
        : WatchedView(
            stream: _mine,
            what: 'Reading the households',
            builder: (context, mine) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ..._places(mine),
                ..._pets(mine),
                const SizedBox(height: 24),
                _bringThem(mine),
              ],
            ),
          ),
  );

  List<Widget> _places(List<Household> mine) => [
    const Text('Bring the pets and events on this phone into'),
    RadioGroup<_Place>(
      groupValue: _place,
      onChanged: (place) => unawaited(_pick(place!)),
      child: Column(
        children: [
          for (final household in mine)
            RadioListTile<_Place>(value: (householdId: household.id), title: Text(household.name)),
          const RadioListTile<_Place>(
            value: (householdId: null),
            title: Text('A new household of my own'),
          ),
        ],
      ),
    ),
  ];

  Household? _picked(List<Household> mine) =>
      mine.where((household) => household.id == _place?.householdId).firstOrNull;

  List<Widget> _pets(List<Household> mine) => [
    if (_failed) StillOnThisPhone(onTryAgain: () => unawaited(_pick(_place!))),
    if ((_picked(mine), _questions) case (final household?, final questions?))
      SamePetQuestions(
        householdName: household.name,
        questions: questions,
        answers: _answers,
        onChanged: (answers) => setState(() => _answers = answers),
      ),
  ];

  Widget _bringThem(List<Household> mine) {
    final there = _place?.householdId == null || _picked(mine) != null;
    final ready = there && (_questions?.every(_answers.containsKey) ?? false);
    return FilledButton(
      onPressed: ready ? () => setState(() => _moving = true) : null,
      child: const Text('Bring them'),
    );
  }
}
