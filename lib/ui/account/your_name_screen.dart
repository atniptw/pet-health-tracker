import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/report_failure.dart';
import '../../domain/person.dart';
import '../app_scope.dart';
import '../common/name_field.dart';
import '../common/read_failure.dart';

/// Asks for the name the others in the household see (FR-012), filled in
/// with the signed-in person's. If that can't be read, the field starts
/// empty.
class YourNameScreen extends StatefulWidget {
  const YourNameScreen({super.key, required this.onSaved});

  /// Runs each time "Continue" has saved the name, unless the person has left
  /// the screen.
  final VoidCallback onSaved;

  @override
  State<YourNameScreen> createState() => _YourNameScreenState();
}

class _YourNameScreenState extends State<YourNameScreen> {
  final _name = TextEditingController();
  StreamSubscription<Person?>? _person;
  var _read = false;
  var _saving = false;

  /// Before the first build, starts reading the name.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _person ??= AppScope.of(context).accounts!.watchPerson().listen(
      (person) {
        if (person != null) _fillIn(person.displayName);
      },
      onError: (Object _, StackTrace stack) {
        reportReadFailure('Reading the name', stack);
        _fillIn('');
      },
    );
  }

  /// Shows the field with [name], and stops following the person, so later
  /// changes don't replace what is typed.
  void _fillIn(String name) {
    unawaited(_person?.cancel());
    setState(() {
      _name.text = name;
      _read = true;
    });
  }

  @override
  void dispose() {
    unawaited(_person?.cancel());
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    var saved = false;
    try {
      await AppScope.of(context).accounts!.rename(_name.text);
      saved = true;
    } on Object catch (_, stack) {
      reportFailure('Saving the name', stack);
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (saved && (ModalRoute.isCurrentOf(context) ?? false)) widget.onSaved();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Your name')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Your name, as the others in your household see it'),
        if (_read) ...[
          const SizedBox(height: 8),
          NameField(controller: _name),
          const SizedBox(height: 24),
          NameSubmitButton(name: _name, saving: _saving, label: 'Continue', onPressed: _save),
        ],
      ],
    ),
  );
}
