import 'package:flutter/material.dart';

import '../../data/repositories.dart';
import '../../domain/pet.dart';
import '../app_scope.dart';
import '../common/watched_view.dart';
import '../household/household_title.dart';
import '../household/sharing_screens.dart';
import 'archived_pets_screen.dart';
import 'pet_form.dart';

/// Asks for the first pet with the pet form. Once saved, "Save" stays
/// disabled and the screen stays put: the app's start screen choice, which
/// follows the active pets, replaces it.
///
/// While there are archived pets, "See archived pets" opens them. A failed
/// read of them is reported to the app's error handler and leaves the link
/// out until they are read. The sharing screens are offered next to it. In a
/// household, the title is its name, which opens the person's households.
class FirstPetScreen extends StatefulWidget {
  const FirstPetScreen({super.key, required this.clock});

  /// Passed to the archived pets screen and the sharing screens.
  final Clock clock;

  @override
  State<FirstPetScreen> createState() => _FirstPetScreenState();
}

class _FirstPetScreenState extends State<FirstPetScreen> {
  static const _addFirst = 'Add your first pet';

  PetRepository? _repository;
  late Stream<List<Pet>> _archived;

  /// Before the first build, and whenever [AppScope] holds another pet
  /// repository than before, reads the archived pets from it.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = AppScope.of(context).pets;
    if (repository == _repository) return;
    _repository = repository;
    _archived = repository.watchArchived();
  }

  @override
  Widget build(BuildContext context) {
    final household = AppScope.of(context).household;
    return Scaffold(
      appBar: AppBar(title: household == null ? const Text(_addFirst) : HouseholdTitle(household)),
      body: Column(
        children: [
          if (household != null) _heading(context),
          const Expanded(child: PetForm()),
          SafeArea(
            top: false,
            child: Wrap(
              alignment: WrapAlignment.center,
              children: [
                _archivedPets(),
                for (final screen in SharingScreen.offered(AppScope.of(context), widget.clock))
                  TextButton(onPressed: () => screen.open(context), child: Text(screen.label)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _heading(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
    child: Semantics(
      header: true,
      child: Text(_addFirst, style: Theme.of(context).textTheme.headlineSmall),
    ),
  );

  Widget _archivedPets() => WatchedView(
    stream: _archived,
    what: 'Reading the archived pets',
    builder: (context, archived) => archived.isEmpty
        ? const SizedBox.shrink()
        : TextButton(
            onPressed: () => ArchivedPetsScreen.open(context, widget.clock),
            child: const Text('See archived pets'),
          ),
  );
}
