import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/report_failure.dart';
import '../../data/repositories.dart';
import '../../domain/household.dart';
import '../app_scope.dart';
import 'moving_records.dart';
import 'same_pet_questions.dart';

/// Somewhere the records can go: one of the person's households, or a new
/// one when [household] is null.
typedef RecordsPlace = ({Household? household, String label});

/// The id of the household picked, or null for a new one.
typedef _Picked = ({String? householdId});

/// Asks which of [places] the pets and events on the phone go into, and
/// which same-named pets are the same (Clarifications 2026-11-29). Then moves
/// them there and goes back to the app's first screen, on a household's log.
class BringRecordsForm extends StatefulWidget {
  const BringRecordsForm({
    super.key,
    this.heading,
    required this.places,
    required this.confirm,
    this.opens,
  });

  /// Shown above [places].
  final String? heading;

  final List<RecordsPlace> places;

  /// The label of the button that moves the records.
  final String confirm;

  /// The household whose log shows afterwards; null for the one the records
  /// went into. When they were already moving into another household, that
  /// one's log shows instead.
  final String? opens;

  @override
  State<BringRecordsForm> createState() => _BringRecordsFormState();
}

class _BringRecordsFormState extends State<BringRecordsForm> {
  _Picked? _picked;

  /// The questions about the picked household's pets; null until they are
  /// read.
  List<SamePetQuestion>? _questions;
  Map<SamePetQuestion, bool> _answers = const {};
  var _failed = false;
  var _moving = false;

  HouseholdRepository get _repository => AppScope.of(context).households!;

  /// Reads the questions about [picked]'s pets, unless another place is
  /// picked meanwhile. A failed read is reported and can be tried again.
  Future<void> _pick(_Picked picked) async {
    setState(() {
      _picked = picked;
      _questions = picked.householdId == null ? const [] : null;
      _answers = const {};
      _failed = false;
    });
    if (picked.householdId case final householdId?) {
      List<SamePetQuestion>? questions;
      try {
        questions = await _repository.samePets(householdId);
      } on Object catch (_, stack) {
        reportFailure('Reading the same-named pets', stack);
      }
      if (!mounted || _picked != picked) return;
      setState(() {
        _questions = questions;
        _failed = questions == null;
      });
    }
  }

  /// Run again, carries on with the same household: [_picked] holds it once
  /// it is made, and [HouseholdRepository.create] returns one still being
  /// made.
  Future<void> _move(HouseholdRepository repository, VoidCallback onProgress) async {
    final householdId = _picked!.householdId ?? (await repository.create()).id;
    _picked = (householdId: householdId);
    onProgress();
    await repository.bringPhoneRecords(
      householdId,
      samePets: SamePetQuestions.samePets(_answers),
      onProgress: onProgress,
    );
  }

  void _showLog(String? elsewhereId) {
    AppScope.of(context).showHousehold!(elsewhereId ?? widget.opens ?? _picked!.householdId!);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final repository = _repository;
    if (_moving) {
      return MovingRecords(move: (onProgress) => _move(repository, onProgress), onMoved: _showLog);
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (widget.heading case final heading?) Text(heading),
        _places(),
        ..._pets(),
        const SizedBox(height: 24),
        _confirm(),
      ],
    );
  }

  Widget _places() => RadioGroup<_Picked>(
    groupValue: _picked,
    onChanged: (picked) => unawaited(_pick(picked!)),
    child: Column(
      children: [
        for (final (:household, :label) in widget.places)
          RadioListTile<_Picked>(value: (householdId: household?.id), title: Text(label)),
      ],
    ),
  );

  /// The place picked, unless it is gone.
  RecordsPlace? get _place => _picked == null
      ? null
      : widget.places.where((place) => place.household?.id == _picked!.householdId).firstOrNull;

  List<Widget> _pets() => [
    if (_failed) StillOnThisPhone(onTryAgain: () => unawaited(_pick(_picked!))),
    if ((_place?.household, _questions) case (final household?, final questions?))
      SamePetQuestions(
        householdName: household.name,
        questions: questions,
        answers: _answers,
        onChanged: (answers) => setState(() => _answers = answers),
      ),
  ];

  Widget _confirm() {
    final ready = _place != null && (_questions?.every(_answers.containsKey) ?? false);
    return FilledButton(
      onPressed: ready ? () => setState(() => _moving = true) : null,
      child: Text(widget.confirm),
    );
  }
}
