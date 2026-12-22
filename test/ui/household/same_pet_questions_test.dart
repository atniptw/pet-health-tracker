import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/ui/household/same_pet_questions.dart';

SamePetQuestion question(String phonePet, String householdPet) => SamePetQuestion(
  phonePetId: phonePet,
  phonePetName: phonePet,
  householdPetId: householdPet,
  householdPetName: householdPet.toUpperCase(),
);

void main() {
  testWidgets('002-FR-002: a phone pet is the same as at most one household pet', (tester) async {
    final first = question('max', 'max-1');
    final second = question('max', 'max-2');
    final other = question('mia', 'mia-1');
    var answers = <SamePetQuestion, bool>{};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SamePetQuestions(
              householdName: 'Home',
              questions: [first, second, other],
              answers: answers,
              onChanged: (changed) => setState(() => answers = changed),
            ),
          ),
        ),
      ),
    );
    Future<void> answer(int index, String label) async {
      await tester.tap(find.widgetWithText(ChoiceChip, label).at(index));
      await tester.pump();
    }

    expect(find.text("Is your max the same pet as Home's MAX-1?"), findsOneWidget);
    await answer(0, 'Different pet');
    expect(answers, {first: false});

    await answer(0, 'Same pet');
    expect(answers, {first: true, second: false});

    await answer(1, 'Same pet');
    await answer(2, 'Same pet');
    expect(answers, {first: false, second: true, other: true});
    expect(SamePetQuestions.samePets(answers), {'max': 'max-2', 'mia': 'mia-1'});

    await answer(1, 'Different pet');
    expect(SamePetQuestions.samePets(answers), {'mia': 'mia-1'});
  });
}
