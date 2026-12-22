import 'package:flutter/material.dart';

import '../../data/repositories.dart';
import '../common/value_choices.dart';

/// Asks, for each of [questions], whether the phone's pet is the household's
/// (Clarifications 2026-11-29).
class SamePetQuestions extends StatelessWidget {
  const SamePetQuestions({
    super.key,
    required this.householdName,
    required this.questions,
    required this.answers,
    required this.onChanged,
  });

  final String householdName;
  final List<SamePetQuestion> questions;

  /// Whether it is the same pet, for each question answered.
  final Map<SamePetQuestion, bool> answers;

  /// Gets the answers with the one just given.
  final ValueChanged<Map<SamePetQuestion, bool>> onChanged;

  /// Each phone pet answered as the same, with the household pet it is.
  static Map<String, String> samePets(Map<SamePetQuestion, bool> answers) => {
    for (final MapEntry(key: question, value: same) in answers.entries)
      if (same) question.phonePetId: question.householdPetId,
  };

  /// A phone pet is the same as at most one household pet, so "Same pet"
  /// answers its other questions with "Different pet".
  void _answer(SamePetQuestion answered, bool same) => onChanged({
    ...answers,
    if (same)
      for (final question in questions)
        if (question.phonePetId == answered.phonePetId) question: false,
    answered: same,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final question in questions) ...[
        const SizedBox(height: 16),
        Text(
          "Is your ${question.phonePetName} the same pet as $householdName's "
          '${question.householdPetName}?',
        ),
        ValueChoices<bool?>(
          values: const [true, false],
          label: (same) => same! ? 'Same pet' : 'Different pet',
          picked: answers[question],
          onPicked: (same) => _answer(question, same!),
        ),
      ],
    ],
  );
}
