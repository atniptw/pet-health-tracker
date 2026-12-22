import 'package:flutter/material.dart';

import 'data/repositories.dart';
import 'domain/pet.dart';
import 'ui/app_scope.dart';
import 'ui/common/watched_view.dart';
import 'ui/household/bring_records_screen.dart';
import 'ui/log/log_screen.dart';
import 'ui/pets/first_pet_screen.dart';

/// The app on the repositories in the [AppScope] above it: the first pet
/// screen while there are no active pets, and the log screen otherwise.
class App extends StatelessWidget {
  const App({super.key, required this.clock});

  final Clock clock;

  /// Shown when the active pets can't be read before any have been.
  static const loadFailed = "Your pets couldn't be loaded. Close the app and open it again.";

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Pet Health Tracker',
    home: _StartScreen(clock: clock),
  );
}

/// Follows the active pets and shows the screen they call for, keeping the
/// log screen's state while pets are added or changed.
///
/// A failed read is reported to the app's error handler and keeps the last
/// pets read; before any have been read, it shows [App.loadFailed].
///
/// Opens Bring records when [AppScope.asksToBring] comes to be set.
class _StartScreen extends StatefulWidget {
  const _StartScreen({required this.clock});

  final Clock clock;

  @override
  State<_StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<_StartScreen> {
  PetRepository? _pets;
  late Stream<List<Pet>> _active;
  bool _askedToBring = false;

  /// Before the first build, and whenever [AppScope] holds another pet
  /// repository than before, follows the active pets in it.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppScope.of(context);
    if (scope.asksToBring && !_askedToBring) {
      // The navigator can't open a screen while it is being built.
      WidgetsBinding.instance.addPostFrameCallback((_) => BringRecordsScreen.open(context));
    }
    _askedToBring = scope.asksToBring;
    if (scope.pets == _pets) return;
    _pets = scope.pets;
    _active = scope.pets.watchActive();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      child: WatchedView(
        stream: _active,
        what: 'Reading the active pets',
        loadFailed: App.loadFailed,
        builder: (context, active) =>
            active.isEmpty ? FirstPetScreen(clock: widget.clock) : LogScreen(clock: widget.clock),
      ),
    );
  }
}
