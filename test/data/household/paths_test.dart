import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/household/paths.dart';

void main() {
  test('a person is under people', () {
    expect(personPath('u1'), 'people/u1');
  });

  test('a household and its collections are under households/{householdId}', () {
    expect(householdPath('h1'), 'households/h1');
    expect(membersPath('h1'), 'households/h1/members');
    expect(namesPath('h1'), 'households/h1/names');
    expect(invitesPath('h1'), 'households/h1/invites');
    expect(petsPath('h1'), 'households/h1/pets');
    expect(eventTypesPath('h1'), 'households/h1/eventTypes');
    expect(eventsPath('h1'), 'households/h1/events');
  });
}
